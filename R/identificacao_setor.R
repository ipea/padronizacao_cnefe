# codigo_uf <- 11
# census_tracts_2022 <- tar_read(census_tracts_2022)
# historico_setores <- tar_read(historico_setores)
#' identifica o setor censitario ao qual cada endereco do cnefe pertence.
#'
#' quatro tentativas, em ordem; a primeira que resolve o endereco fica registrada
#' na coluna `step`:
#'
#'   1  o codigo de setor que o cnefe traz eh um setor PUBLICADO de 2022      (tabular)
#'   2  o codigo eh PRELIMINAR de 2022: entre os setores publicados que o
#'      sucederam (tabela do IBGE), fica com o que CONTEM o ponto              (tabular + contencao)
#'   3  join espacial: o ponto cai dentro de um poligono de 2022 da UF         (geometrica)
#'   4  o ponto nao cai em poligono nenhum: setor mais proximo no municipio   (geometrica)
#'
#' os codigos do cnefe ausentes da malha publicada sao preliminares de 2022, nao de
#' 2010 (issue #28). a tentativa 2 exige contencao porque confiar no sucessor, ou
#' escolher o mais proximo, troca o setor de ~0,2 % dos pontos por um vizinho que
#' nao os contem (quality_reports/issues/2026-12-02_setores-preliminares-2022/).
#'
#' @param codigo_uf codigo IBGE da UF
#' @param census_tracts_2022 caminho do parquet da malha (target census_tracts_2022)
#' @param historico_setores caminhos devolvidos por download_historico_setores();
#'   o parquet do crosswalk eh o que se usa
#' @param dir_destino pasta de saida; o default eh a do pipeline. o argumento existe
#'   para testes antes/depois escreverem fora de data/. a saida eh microdado restrito
#'   (confidential-data.md): qualquer pasta alternativa tem de estar no .gitignore
identificar_setores <- function(codigo_uf,
                                census_tracts_2022,
                                historico_setores,
                                dir_destino = "./data/relacao_endereco_setor/2022") {

  data.table::setDTthreads(1)

  # prefixos (UF = 2 digitos, municipio = 7) por aritmetica inteira, nao por
  # substring(): as.character() de um double com poucos digitos significativos
  # vira notacao cientifica e o prefixo sairia errado. 15 digitos < 2^53, exato.

  # crosswalk preliminar -> publicado, so da UF
  arq_cross_walk <- historico_setores[grepl("\\.parquet$", historico_setores)]
  cross_walk <- arrow::read_parquet(
    arq_cross_walk,
    col_select = c("code_tract_2022", "code_tract_2022_preliminar")
  ) |>
    dplyr::mutate(code_state = code_tract_2022 %/% 1e13) |>
    dplyr::filter(code_state == codigo_uf) |>
    dplyr::select(-code_state) |>
    unique()

  # carrega cnefe
  cnefe <- ipeadatalake::ler_cnefe(
      ano = 2022,
      colunas = c("code_state", "code_address", "lon", "lat", "code_sector"),
      verboso = FALSE
    )

  # filtra cnefe uf e converte codigo do setor para numerico
    # o cnefe pode conter linhas duplicadas. na tabela original, esses registros
    # servem pra indicar quando o mesmo endereco/estabelecimento pode possuir
    # finalidades diferentes (e.g. uma linha se refere ao endereço quando usado
    # como domicilio particular, outra ao endereço quando usado como
    # estabelecimento de saude). como no nosso caso essa diferenca nao importa,
    # mantemos apenas registros unicos.
  cnefe <- cnefe |>
    dplyr::filter(code_state == codigo_uf) |>
    unique() |>
    dplyr::compute() |>
    dplyr::mutate(code_sector = stringr::str_remove(code_sector, "P$")) |>
    dplyr::mutate(code_sector = as.numeric(code_sector))

  setores_22 <- unique(cross_walk$code_tract_2022)

  cnefe <- cnefe |>
    dplyr::mutate(in_22 = code_sector %in% setores_22) |>
    dplyr::compute()

  # o unique() acima remove duplicatas de linha inteira, nao de code_address. as
  # tentativas abaixo separam os pontos linha a linha (filter(!in_22)), entao um
  # code_address repetido com code_sector diferente seria resolvido duas vezes e
  # passaria pela checagem de contagem no fim; agregar_cnefe() ficaria com um dos
  # dois setores em silencio. falhar aqui eh melhor.
  contagem <- cnefe |>
    dplyr::summarise(n = dplyr::n(), n_enderecos = dplyr::n_distinct(code_address)) |>
    dplyr::collect()
  if (contagem$n != contagem$n_enderecos) {
    stop("erro: ", contagem$n - contagem$n_enderecos,
         " linha(s) do cnefe com code_address repetido na UF ", codigo_uf)
  }


  # tentativa 1 - codigo publicado de 2022 ----------------------------------------
  cnefe1_ja_com_setor <- cnefe |>
    dplyr::filter(in_22 == TRUE) |>
    dplyr::select(code_address, code_sector) |>
    dplyr::mutate(step = 1) |>
    dplyr::collect()

  # cria cnefe_ainda_sem_setor: o complemento da tentativa 1 eh a propria coluna
  # in_22 ja materializada na linha, sem precisar devolver ao arrow a lista de
  # code_address coletada (in_22 eh FALSE tambem quando code_sector eh NA)
  cnefe_ainda_sem_setor <- cnefe |>
    dplyr::filter(!in_22) |>
    dplyr::collect()

  # cria tabelas vazias das proximas etapas
  cnefe2_com_setor_preliminar <- data.frame(code_address = NA, code_sector = NA, step = 2)
  cnefe3_com_setor_join <- data.frame(code_address = NA, code_sector = NA, step = 3)
  cnefe4_com_setor_dist <- data.frame(code_address = NA, code_sector = NA, step = 4)


  # Malha de setores de 22 ----------------------------------------------

  setores <- duckspatial::ddbs_open_dataset(census_tracts_2022) |>
    dplyr::filter(code_state == codigo_uf) |>
    duckspatial::ddbs_collect()

  # coloca malha de setores no duckdb
  con <- duckspatial::ddbs_create_conn("tempdir")
  on.exit(duckdb::dbDisconnect(con), add = TRUE)

  # duckdb 2.0.1 falhou em um ramo com "Corrupted Roaring segment" ao reler o banco em
  # disco (tempdir); roaring eh a compressao de mascaras de validade introduzida no 1.2.
  # Desligar o metodo evita o bug sem alterar resultados. Precisa vir antes de qualquer
  # escrita nesta conexao.
  DBI::dbExecute(con, "SET disabled_compression_methods = 'roaring';")

  duckspatial::ddbs_write_table(con, setores, "setores", overwrite = TRUE)

  # a tentativa 1 confia na lista de setores publicados do historico do IBGE; ela
  # tem de coincidir com a malha, senao um codigo sem poligono passaria em silencio
  sem_poligono <- setdiff(setores_22, as.numeric(setores$code_tract))
  if (length(sem_poligono) > 0) {
    stop("erro: ", length(sem_poligono), " setor(es) do historico do IBGE sem poligono na malha")
  }

  # daqui pra frente começam as operações espaciais
  # converte cnefe_ainda_sem_setor to sf
  data.table::setindex(cnefe_ainda_sem_setor, NULL)
  data.table::setDF(cnefe_ainda_sem_setor)
  cnefe_ainda_sem_setor <- sf::st_as_sf(cnefe_ainda_sem_setor, coords = c("lon", "lat"), crs = 4674)


  # tentativa 2 - codigo preliminar de 2022 + contencao ---------------------------
  # o codigo declarado eh preliminar; os candidatos sao os setores publicados que o
  # sucederam (1 ou varios). fica com o candidato cujo poligono contem o ponto.
  # se nenhum contem, o endereco segue para o join espacial na UF inteira.

  if (nrow(cnefe_ainda_sem_setor) > 0) {

    cnefe_preliminar <- cnefe_ainda_sem_setor |>
      dplyr::filter(code_sector %in% cross_walk$code_tract_2022_preliminar) |>
      dplyr::select(code_address, code_sector, geometry)

    if (nrow(cnefe_preliminar) > 0) {

      duckspatial::ddbs_write_table(con, cnefe_preliminar, "cnefe_preliminar", overwrite = TRUE)
      duckdb::dbWriteTable(con, "cross_walk", as.data.frame(cross_walk), overwrite = TRUE)

      # query
      # 1 liga cada ponto aos setores publicados sucessores do seu codigo preliminar;
      # 2 mantem so os candidatos cujo poligono contem o ponto (ST_CoveredBy: ponto
      #   sobre a borda conta como dentro, como em ajustar_pontos_fora_do_setor());
      # 3 CAST para BIGINT evita comparar doubles (codigos de 15 digitos sao exatos);
      # 4 um setor multipart tem uma linha por parte na malha, e um ponto sobre a
      #   borda comum de dois sucessores eh coberto pelos dois; o ORDER BY prefere o
      #   setor que o contem estritamente e desempata pelo codigo, para o resultado
      #   nao depender da ordem em que o duckdb varre as linhas.
      q_preliminar <- glue::glue(
        "SELECT
            c.code_address,
            s.code_tract AS code_sector
        FROM cnefe_preliminar AS c
        JOIN cross_walk AS k
            ON CAST(c.code_sector AS BIGINT) = CAST(k.code_tract_2022_preliminar AS BIGINT)
        JOIN setores AS s
            ON CAST(k.code_tract_2022 AS BIGINT) = CAST(s.code_tract AS BIGINT)
        WHERE ST_CoveredBy(c.geometry, s.geometry)
        QUALIFY ROW_NUMBER() OVER (
            PARTITION BY c.code_address
            ORDER BY NOT ST_Within(c.geometry, s.geometry), s.code_tract
            ) = 1;")

      cnefe2_com_setor_preliminar <- DBI::dbGetQuery(con, q_preliminar) |>
        dplyr::mutate(step = 2)

      for (tbl in c("cnefe_preliminar", "cross_walk")) {
        DBI::dbExecute(con, glue::glue("DROP TABLE IF EXISTS {tbl};"))
      }

      # atualiza cnefe_ainda_sem_setor
      cnefe_ainda_sem_setor <- cnefe_ainda_sem_setor |>
        dplyr::filter_out(code_address %in% cnefe2_com_setor_preliminar$code_address)
    }
  }


  # tentativa 3 - join espacial ----------------------------------------------

  # para os casos do cnefe cujo setor nao foi encontrado, vamos fazer join
  # espacial para identificar o setor em que cada observação do cnefe se encontra

  if (nrow(cnefe_ainda_sem_setor)>0) {

    temp_join <- duckspatial::ddbs_join(
      x = cnefe_ainda_sem_setor,
      y = "setores",
      join = 'within',
      conn = con
      ) |>
      duckspatial::ddbs_drop_geometry() |>
      dplyr::select(code_address, code_sector, code_tract) |>
      dplyr::collect() |>
      unique()

    if (nrow(temp_join)>0) {
      cnefe3_com_setor_join <- temp_join |>
        dplyr::filter_out(is.na(code_tract)) |> # mantem apenas os encontrados
        dplyr::select(-code_sector) |>  # dropa o codigo do setor q estava registrado no cnefe
        dplyr::select(code_address, code_sector = code_tract) |>
        dplyr::mutate(step = 3)

        }

    # atualiza cnefe_ainda_sem_setor
    cnefe_ainda_sem_setor <- cnefe_ainda_sem_setor |>
      dplyr::filter_out(code_address %in% cnefe3_com_setor_join$code_address)

  }


  # tentativa 4 - distancia espacial ----------------------------------------------

  #' ainda podem existir enderecos sem correspondência com nenhum setor de 2022,
  #' porque estes pontos estão um pouco pra fora dos setores de 22
  #' dai pega o setor mais proximo

  if (nrow(cnefe_ainda_sem_setor) > 0) {

    cnefe_none <- cnefe_ainda_sem_setor |>
      dplyr::mutate(code_muni = code_sector %/% 1e8) |>
      dplyr::select(code_muni, code_address, code_sector, geometry)

    duckspatial::ddbs_write_table(con, cnefe_none, "cnefe_none", overwrite = TRUE)

    # query
    # 1 restricts candidate polygons to the same municipality;
    # 2 calculates the point-to-polygon distance in metres: ST_Distance_Sphere only
    #   accepts POINTs, so the polygon is reduced to its closest boundary point
    #   (same construction as ajustar_pontos_fora_do_setor());
    # 3 ranks polygons from closest to farthest for each code_address;
    # 4 returns only the closest code_tract.
    q2 <- glue::glue(
      "SELECT
          c.code_address,
          s.code_tract AS code_sector
      FROM cnefe_none AS c
      JOIN setores AS s
          ON c.code_muni = s.code_muni
      QUALIFY ROW_NUMBER() OVER (
          PARTITION BY c.code_address
          ORDER BY ST_Distance_Sphere(c.geometry, ST_ClosestPoint(ST_Boundary(s.geometry), c.geometry)),
                   s.code_tract
          ) = 1;")

    cnefe4_com_setor_dist <- DBI::dbGetQuery(con, q2) |>
      dplyr::mutate(step = 4)

    # base de cnefe_ainda_sem_setor deve ter 0 linhas
    cnefe_ainda_sem_setor <- cnefe_ainda_sem_setor |>
      dplyr::filter_out(code_address %in% cnefe4_com_setor_dist$code_address)

    if(nrow(cnefe_ainda_sem_setor) != 0) {
      stop('erro: ainda tem ponto cnefe sem setor cnefe4_com_setor_dist')
    }

  }

  # junta todas tentativas ----------------------------------------------
  cnefe_setores_corrigidos <- dplyr::bind_rows(
    cnefe1_ja_com_setor,
    cnefe2_com_setor_preliminar,
    cnefe3_com_setor_join,
    cnefe4_com_setor_dist
    ) |>
    na.omit()


  # isso deveria ser igual
  if (isFALSE(nrow(cnefe_setores_corrigidos) == nrow(cnefe))) {
    stop("erro: ainda tem ponto cnefe sem setor ao final")
    }


  df_final <- cnefe_setores_corrigidos |>
    dplyr::mutate(code_state = code_sector %/% 1e13) |>
    dplyr::arrange(code_address)

  # ultimo passo - ajusta pontos que caem fora do setor atribuido ---------------
  # a tentativa 1 herda o code_sector declarado no proprio cnefe, que nunca passou
  # por verificacao geometrica, e a tentativa 4 atribui o setor mais proximo dentro
  # do municipio, por proximidade e nao por contencao. por isso parte dos pontos
  # termina com um setor cujo poligono nao contem o ponto. aqui esses casos sao
  # detectados e o ponto eh deslocado para a borda do seu setor.
  # distinct() roda no arrow antes do collect(): o unique() de base R sobre o
  # data.frame coletado era ~10x mais lento na mesma tabela
  coords_originais <- cnefe |>
    dplyr::select(code_address, lon, lat) |>
    dplyr::distinct() |>
    dplyr::collect()

  n_linhas_antes <- nrow(df_final)

  df_final <- dplyr::left_join(df_final, coords_originais, by = "code_address")

  # um code_address com duas coordenadas diferentes duplicaria linhas aqui e
  # contaminaria a agregacao adiante. falhar eh melhor que propagar.
  if (isFALSE(nrow(df_final) == n_linhas_antes)) {
    stop("erro: join das coordenadas originais duplicou linhas de df_final")
  }

  # calcula distancias entre ponto e setor e faz snap
  # snap: o ponto que estiver numa distancia menor do que dist_max_metros é deslocado (snap na borda do setor)
  # ponto acima de dist_max_metros em codigo de setor rejeitado
  df_final <- ajustar_pontos_fora_do_setor(
    df = df_final,
    con = con,
    tabela_setores = "setores",
    dist_max_metros = 1000
  )


  if (!dir.exists(dir_destino)) {
    dir.create(dir_destino, recursive = TRUE)
  }

  sigla_uf <- enderecobr::padronizar_estados(codigo_uf, formato = "sigla")

  arq_destino <- file.path(
    dir_destino,
    glue::glue("{codigo_uf}_{sigla_uf}.parquet")
  )


  arrow::write_parquet(df_final, sink = arq_destino)

  return(arq_destino)
}


# df <- df_final
# con <- duckspatial::ddbs_create_conn("tempdir")
#' resolve a incoerencia entre o ponto do cnefe e o poligono do setor que lhe foi
#' atribuido por identificar_setores(). tres desfechos possiveis:
#'
#'   - ponto dentro do setor            -> nada muda (dist_metros 0, ajustado FALSE)
#'   - ponto fora, ate dist_max_metros  -> deslocado para a borda (ajustado TRUE)
#'   - ponto fora, acima do limite      -> coordenada original preservada,
#'                                         code_sector vira NA (ajustado FALSE) e o
#'                                         codigo descartado eh guardado em
#'                                         code_sector_rejeitado
#'
#' o terceiro caso existe porque distancia grande indica setor atribuido errado, nao
#' coordenada imprecisa: deslocar o ponto nesse caso inventaria uma localizacao com
#' aparencia de precisa. preferimos perder o setor a fabricar coordenada.
#' em todos os casos dist_metros guarda a distancia medida, logo
#' `is.na(code_sector) & dist_metros > 0` identifica os rejeitados.
#'
#' @param df data.frame com code_address, code_sector, lon, lat (coords originais)
#' @param con conexao duckdb criada por duckspatial::ddbs_create_conn()
#' @param tabela_setores nome da tabela de setores ja gravada no duckdb
#' @param dist_max_metros limite de deslocamento; acima dele o setor vira NA
ajustar_pontos_fora_do_setor <- function(df,
                                        con,
                                        tabela_setores = "setores",
                                        dist_max_metros = 1000) {

  cli::cli_progress_step("Ajustando pontos que caem fora do setor atribuido")

  # a tabela de setores tem mais de uma linha por setor: a malha de 2022 guarda
  # cada parte de um setor multipart como uma linha propria. sem dissolver, um
  # ponto que esta dentro da parte B do seu proprio setor seria classificado como
  # fora da parte A e deslocado indevidamente.
  duckspatial::ddbs_union_agg(
    x = tabela_setores,
    by = "code_tract",
    conn = con,
    name = "setores_dissolvidos",
    overwrite = TRUE,
    quiet = TRUE
  )

  duckdb::dbWriteTable(
    con,
    "pontos_originais",
    df[, c("code_address", "code_sector", "lon", "lat")],
    overwrite = TRUE
  )

  # duckspatial nao expoe ponto-mais-proximo, dai o SQL do duckdb aqui.
  #  - o join eh por codigo de setor (equi-join), nao espacial: um hash join
  #    seguido de um ST_CoveredBy por linha, que eh o que torna o passo barato.
  #  - CAST para BIGINT evita comparar doubles; os codigos tem 15 digitos, logo
  #    sao exatos em double (< 2^53).
  #  - ST_CoveredBy, nao ST_Within: ponto exatamente sobre a borda conta como
  #    dentro e nao eh deslocado para si mesmo.
  #  - dentro = TRUE quando nao ha poligono para o setor (COALESCE), de modo que o
  #    ponto fica intocado; esses casos sao contados em sem_setor e reportados.
  #  - ST_Distance_Sphere devolve metros; ST_Distance em lon/lat devolveria graus.
  #  - a distancia eh medida sempre, mesmo para quem sera rejeitado, porque ela eh
  #    a justificativa registrada da rejeicao.
  q_ajuste <- glue::glue(
    "CREATE OR REPLACE TABLE pontos_ajustados AS
     WITH j AS (
       SELECT p.code_address,
              p.code_sector,
              ST_Point(p.lon, p.lat) AS g_ponto,
              s.geometry AS g_setor
       FROM pontos_originais p
       LEFT JOIN setores_dissolvidos s
         ON CAST(p.code_sector AS BIGINT) = CAST(s.code_tract AS BIGINT)
     ),
     teste AS (
       SELECT code_address, code_sector, g_ponto, g_setor,
              g_setor IS NULL AS sem_setor,
              COALESCE(ST_CoveredBy(g_ponto, g_setor), TRUE) AS dentro
       FROM j
     ),
     candidato AS (
       SELECT code_address, code_sector, g_ponto, sem_setor, dentro,
              CASE
                WHEN dentro THEN g_ponto
                ELSE ST_ClosestPoint(ST_Boundary(g_setor), g_ponto)
              END AS g_borda
       FROM teste
     ),
     medido AS (
       SELECT code_address, code_sector, g_ponto, g_borda, sem_setor, dentro,
              CASE
                WHEN dentro THEN 0.0
                ELSE ST_Distance_Sphere(g_ponto, g_borda)
              END AS dist_metros
       FROM candidato
     ),
     decisao AS (
       SELECT medido.*,
              (NOT dentro) AND dist_metros > {dist_max_metros} AS rejeitado
       FROM medido
     )
     SELECT code_address,
            CASE WHEN rejeitado THEN NULL ELSE code_sector END AS code_sector,
            CASE WHEN rejeitado THEN code_sector ELSE NULL END AS code_sector_rejeitado,
            ST_X(CASE WHEN rejeitado THEN g_ponto ELSE g_borda END) AS lon,
            ST_Y(CASE WHEN rejeitado THEN g_ponto ELSE g_borda END) AS lat,
            (NOT dentro) AND (NOT rejeitado) AS ajustado,
            dist_metros,
            sem_setor,
            rejeitado
     FROM decisao;"
  )

  n <- DBI::dbExecute(con, q_ajuste)

  pontos_ajustados <- DBI::dbGetQuery(
    con,
    "SELECT code_address, code_sector, code_sector_rejeitado, lon, lat, ajustado, dist_metros,
            sem_setor, rejeitado
       FROM pontos_ajustados;"
  )

  # limpa as tabelas temporarias
  for (tbl in c("setores_dissolvidos", "pontos_originais", "pontos_ajustados")) {
    DBI::dbExecute(con, glue::glue("DROP TABLE IF EXISTS {tbl};"))
  }

  n_linhas_antes <- nrow(df)

  # code_state foi derivado do code_sector antes deste passo e eh mantido: o
  # endereco continua na UF processada mesmo quando o setor eh descartado.
  df$code_sector <- NULL
  df$lon <- NULL
  df$lat <- NULL
  df <- dplyr::left_join(df, pontos_ajustados, by = "code_address")

  if (isFALSE(nrow(df) == n_linhas_antes)) {
    stop("erro: ajuste de pontos fora do setor alterou o numero de linhas")
  }

  # diagnostico
  n_ajustados <- sum(df$ajustado, na.rm = TRUE)
  n_sem_setor <- sum(df$sem_setor, na.rm = TRUE)
  n_rejeitados <- sum(df$rejeitado, na.rm = TRUE)

  cli::cli_inform(
    "Pontos fora do setor deslocados para a borda: {n_ajustados} de {nrow(df)}"
  )

  if (n_sem_setor > 0) {
    cli::cli_inform(
      "Pontos cujo setor nao existe na malha (coordenada original mantida): {n_sem_setor}"
    )
  }

  if (n_rejeitados > 0) {
    dist_max <- max(df$dist_metros, na.rm = TRUE)
    cli::cli_warn(
      c(
        paste(
          "{n_rejeitados} ponto(s) estavam a mais de {dist_max_metros} m do seu",
          "setor: coordenada original preservada e code_sector definido como NA."
        ),
        "i" = "Distancia maxima observada: {round(dist_max)} m.",
        "i" = paste(
          "Distancia grande indica setor atribuido errado, nao coordenada",
          "imprecisa."
        )
      )
    )
  }

  df$sem_setor <- NULL
  df$rejeitado <- NULL

  cli::cli_progress_done()

  return(df)
}

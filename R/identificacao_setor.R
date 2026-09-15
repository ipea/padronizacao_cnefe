# codigo_uf <- 11
# census_tracts_2022 <- tar_read(census_tracts_2022)
# essa funcao identifica o setor censitario ao qual cada endereco pertence
identificar_setores <- function(codigo_uf, census_tracts_2022) {

  # crosswalk de codigo entre setores de 2010 e 2022
  # disponivel em https://geoftp.ibge.gov.br/organizacao_do_territorio/malhas_territoriais/malhas_de_setores_censitarios__divisoes_intramunicipais/censo_2022/Historico_formacao_Setores_Censitarios_2010_2022.xlsx
  cross_walk <- readRDS("./data_raw/tracts_info.rds") |>
    dplyr::select(code_tract_2022, code_tract_2010) |>
    dplyr::mutate(code_state = substring(code_tract_2022, 1, 2) |> as.numeric()) |>
    dplyr::filter(code_state == codigo_uf) |>
    dplyr::select(-code_state) |>
    unique()


  # detecta casos onde um setor de 2010 virou dois setores de 2022  
  cross_walk <- cross_walk |>
      dplyr::group_by(code_tract_2010) |>
      dplyr::mutate(
        one_to_n = dplyr::n_distinct(code_tract_2022)
        ) |>
    dplyr::ungroup()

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

  # determina casos possiveis de correspendencia entre 2010 e 2022
  setores_22 <- unique(cross_walk$code_tract_2022)
  setores_10 <- unique(cross_walk$code_tract_2010)
  
  # apenas in_22 é usado adiante. in_10 e os quatro indicadores derivados
  # alimentavam somente o diagnóstico comentado logo abaixo; para reproduzi-lo,
  # recoloque:
  #   in_10  = code_sector %in% setores_10
  #   only10 = in_10 & !in_22 ; only22 = !in_10 & in_22
  #   both   = in_10 &  in_22 ; none   = !in_10 & !in_22
  #   temp_total <- nrow(cnefe)
  cnefe <- cnefe |>
    dplyr::mutate(in_22 = code_sector %in% setores_22) |>
    dplyr::compute()

  # cnefe |>
  #   dplyr::summarize(
  #     dplyr::across(
  #       c(none, only10, only22, both),
  #       ~ sum(.x) / temp_total
  #     )
  #   ) |>
  #   dplyr::collect()
  #
  # nacional
  #  none only10 only22  both
  #  3.47   4.47   37.1  54.9


  # tentativa 1 - simple left join ----------------------------------------------
  # identifica quais setores do cnefe existem na malha de 2022
  cnefe1_ja_com_setor <- cnefe |>
    dplyr::filter(in_22 == TRUE) |>
    dplyr::select(code_address, code_sector) |>
    dplyr::mutate(step = 1) |>
    dplyr::collect()

  # cria cnefe_ainda_sem_setor
  cnefe_ainda_sem_setor <- cnefe |>
    dplyr::filter_out(code_address %in% cnefe1_ja_com_setor$code_address)

  # cria tabelas vazias das proximas etapas
  cnefe2_com_setor_crosswalk_one2one <- data.frame(code_address=NA, code_sector = NA, step=2)
  cnefe3_com_setor_crosswalk_one2many <- data.frame(code_address=NA, code_sector = NA, step=3)
  cnefe4_com_setor_join <- data.frame(code_address=NA, code_sector = NA, step=4)
  cnefe5_com_setor_dist <- data.frame(code_address=NA, code_sector = NA, step=5)


  # tentativa 2 - cross walk com 2010 one2one ----------------------------------------------

  #' muitos setores no cnefe estao na verdade com codigo de 2010
  #' a solucao aqui eh recuperar o codigo de 2022 usandoo cross walk oficial entre
  #' os codigos de 2010 e 2022
  #' compilada pelo IBGE (crosswalk; fonte:
  #' https://www.ibge.gov.br/geociencias/organizacao-do-territorio/malhas-territoriais/26565-malhas-de-setores-censitarios-divisoes-intramunicipais.html)
  #' versao salva aqui "data_raw/tracts_info.rds"
  #' e aqui https://github.com/ipeaGIT/padronizacao_cnefe/releases/download/v0.5.0/cross_walk_setores_censitarios_2010_2022.parquet

  if (nrow(cnefe_ainda_sem_setor)>0) {

    # detecta casos onde um setor de 2010 virou dois setores de 2022
    # fica apenas com casos de 1 pra 1
    cross_walk_one2one <- cross_walk |>
      dplyr::filter(one_to_n == 1) |>
      dplyr::select(-one_to_n)

    # join quando tabela do cnefe tinha um setor com codigo de 2010
    temp_cross <- dplyr::left_join(
      x= cnefe_ainda_sem_setor,
      y = cross_walk_one2one,
       by = c('code_sector' = 'code_tract_2010')
    ) |>
      dplyr::filter(!is.na(code_tract_2022)) # dropa casos que nao encontra

    # checa se ainda teve algum caso de um setor de 2010 virar dois setores de 2022
    temp_cross <- temp_cross |>
      dplyr::group_by(code_address) |>
      dplyr::mutate(one_to_one = dplyr::n_distinct(code_tract_2022))

    if(isFALSE(all(temp_cross$one_to_one==1))) {
      stop("erro no match de se setores de 2010 pra 2022 one-too-one")
      }

    cnefe2_com_setor_crosswalk_one2one <- temp_cross |>
      dplyr::select(-code_sector) |> # dropa setor original do cnefe para ficarmos com o encontrado
      dplyr::select(code_address, code_sector = code_tract_2022) |>
      dplyr::mutate(step = 2) |>
      dplyr::collect()

    # atualiza cnefe_ainda_sem_setor
    cnefe_ainda_sem_setor <- cnefe_ainda_sem_setor |>
      dplyr::filter_out(code_address %in% cnefe2_com_setor_crosswalk_one2one$code_address) |>
      dplyr::collect()
  }

  # Malha de setores de 22 ----------------------------------------------

  # open census tracts
  setores <- duckspatial::ddbs_open_dataset(census_tracts_2022) |>
    dplyr::filter(code_state == codigo_uf) |>
    duckspatial::ddbs_collect()

  # adiciona os codigos de setores de 2010
  setores <- dplyr::left_join(
    x = setores,
    y = cross_walk |> dplyr::select(code_tract_2022, code_tract_2010),
    by = c('code_tract'='code_tract_2022')
  )

  # coloca malha de setores no duckdb
  con <- duckspatial::ddbs_create_conn("tempdir")
  on.exit(duckdb::dbDisconnect(con), add = TRUE)

  duckspatial::ddbs_write_table(con, setores, "setores", overwrite = TRUE)

  # daqui pra frente começam as operações espaciais
  # converte cnefe_ainda_sem_setor to sf
  data.table::setindex(cnefe_ainda_sem_setor, NULL)
  data.table::setDF(cnefe_ainda_sem_setor)
  cnefe_ainda_sem_setor <- sf::st_as_sf(cnefe_ainda_sem_setor, coords = c("lon", "lat"), crs = 4674)

  # tentativa 3 - cross walk com 2010 one2many ----------------------------------------------
  # pontos do cnefe ainda sem setor, e cujo setor de 2010 virou mais de um setor em 22
  # vamos pegar o setor mais proximo dentrod o mesmo municipio

  if (nrow(cnefe_ainda_sem_setor)>0) {

    # detecta casos onde um setor de 2010 virou dois ou mais setores de 2022
    # fica apenas com casos de 1 pra 1
    cross_walk_one2many <- cross_walk |>
      dplyr::filter(one_to_n > 1) |>
      dplyr::select(-one_to_n)

    # pontos do cnefe ainda sem setor, e cujo setor de 2010 virou mais de um setor em 22
    cnefe_one2many <- cnefe_ainda_sem_setor |>
      dplyr::filter(code_sector %in% cross_walk_one2many$code_tract_2010) |>
      dplyr::mutate(code_muni = substring(code_sector, 1, 7) |> as.numeric()) |>
      dplyr::select(code_muni, code_address, code_sector, geometry)

    duckspatial::ddbs_write_table(con, cnefe_one2many, "cnefe_one2many", overwrite = TRUE)

    # query
    # 1 restricts candidate polygons to the same 2010 census tract;
    # 2 calculates the point-to-polygon distance;
    # 3 ranks polygons from closest to farthest for each code_address;
    # 4 returns only the closest code_tract.
    q1 <- glue::glue(
      "SELECT
          c.code_address,
          s.code_tract AS code_sector
      FROM cnefe_one2many AS c
      JOIN setores AS s
          ON c.code_sector = s.code_tract_2010
      QUALIFY ROW_NUMBER() OVER (
          PARTITION BY c.code_address

          ORDER BY ST_Distance(c.geometry, s.geometry)
          ) = 1;")

    cnefe3_com_setor_crosswalk_one2many <- DBI::dbGetQuery(con, q1) |>
      dplyr::mutate(step = 3)

    # checa se ainda teve algum caso de um setor de 2010 virar dois setores de 2022
    if(isFALSE( nrow(cnefe3_com_setor_crosswalk_one2many) == nrow(cnefe_one2many))) {
      stop("erro no match de one 2010 to many 2022")
      }

    # atualiza cnefe_ainda_sem_setor
    cnefe_ainda_sem_setor <- cnefe_ainda_sem_setor |>
      dplyr::filter_out(code_address %in% cnefe3_com_setor_crosswalk_one2many$code_address)

    # nrow(cnefe_ainda_sem_setor)
    # 50757
  }


  # tentativa 4 - join espacial ----------------------------------------------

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
      cnefe4_com_setor_join <- temp_join |>
        dplyr::filter_out(is.na(code_tract)) |> # mantem apenas os encontrados
        dplyr::select(-code_sector) |>  # dropa o codigo do setor q estava registrado no cnefe
        dplyr::select(code_address, code_sector = code_tract) |>
        dplyr::mutate(step = 4)

        }

    # atualiza cnefe_ainda_sem_setor
    cnefe_ainda_sem_setor <- cnefe_ainda_sem_setor |>
      dplyr::filter_out(code_address %in% cnefe4_com_setor_join$code_address)

  }


  # tentativa 5 - distancia espacial ----------------------------------------------

  #' ainda podem existir enderecos sem correspondência com nenhum setor de 2002,
  #' porque estes pontos estão um pouco pra fora dos setores de 22
  #' dai pega o setor mais proximo

  if (nrow(cnefe_ainda_sem_setor) > 0) {

    # pontos do cnefe ainda sem setor, e cujo setor de 2010 virou mais de um setor em 22
    cnefe_none <- cnefe_ainda_sem_setor |>
      dplyr::mutate(code_muni = substring(code_sector, 1, 7) |> as.numeric()) |>
      dplyr::select(code_muni, code_address, code_sector, geometry)

    duckspatial::ddbs_write_table(con, cnefe_none, "cnefe_none", overwrite = TRUE)

    # query
    # 1 restricts candidate polygons to the same municipality;
    # 2 calculates the point-to-polygon distance;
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
          ORDER BY ST_Distance(c.geometry, s.geometry)
          ) = 1;")

    cnefe5_com_setor_dist <- DBI::dbGetQuery(con, q2) |>
      dplyr::mutate(step = 5)

    # base de cnefe_ainda_sem_setor deve ter 0 linhas
    cnefe_ainda_sem_setor <- cnefe_ainda_sem_setor |>
      dplyr::filter_out(code_address %in% cnefe5_com_setor_dist$code_address)

    if(nrow(cnefe_ainda_sem_setor) != 0) {
      stop('erro: ainda tem ponto cnefe sem setor cnefe5_com_setor_dist')
    }

  }

  # junta todas tentativas ----------------------------------------------
  cnefe_setores_corrigidos <- dplyr::bind_rows(
    cnefe1_ja_com_setor,
    cnefe2_com_setor_crosswalk_one2one,
    cnefe3_com_setor_crosswalk_one2many,
    cnefe4_com_setor_join,
    cnefe5_com_setor_dist
    ) |>
    na.omit()


  # isso deveria ser igual
  if (isFALSE(nrow(cnefe_setores_corrigidos) == nrow(cnefe))) {
    stop("erro: ainda tem ponto cnefe sem setor ao final")
    }


  df_final <- cnefe_setores_corrigidos |>
    dplyr::mutate(code_state = substring(code_sector, 1,2)) |>
    dplyr::mutate(code_state = as.numeric(code_state)) |>
    dplyr::arrange(code_address)

  # ultimo passo - ajusta pontos que caem fora do setor atribuido ---------------
  # as tentativas 1 e 2 herdam o code_sector declarado no proprio cnefe, que nunca
  # passou por verificacao geometrica, e a tentativa 5 atribui o setor mais proximo
  # dentro do municipio, por proximidade e nao por contencao. por isso parte dos
  # pontos termina com um setor cujo poligono nao contem o ponto. aqui esses casos
  # sao detectados e o ponto eh deslocado para a borda do seu setor.
  coords_originais <- cnefe |>
    dplyr::select(code_address, lon, lat) |>
    dplyr::collect() |>
    unique()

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


  dir_destino <- file.path("./data/relacao_endereco_setor/2022")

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

  # a tabela de setores tem mais de uma linha por setor, por dois motivos: a malha
  # de 2022 guarda cada parte de um setor multipart como uma linha propria, e o
  # join com o crosswalk em identificar_setores() multiplica as linhas dos setores
  # de 22 que tem mais de um setor de 2010 como origem. sem dissolver, um ponto que
  # esta dentro da parte B do seu proprio setor seria classificado como fora da
  # parte A e deslocado indevidamente.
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

# arq_cnefe <- tar_read(padronizacao, branches = 1)
# arq_setores <- tar_read(identificacao_setor, branches = 1)
# versao_dados <- tar_read(versao_dados)
# census_tracts_2022 <- tar_read(census_tracts_2022)
agregar_cnefe <- function(arq_cnefe, arq_setores, versao_dados) {
  data.table::setDTthreads(1)

  cnefe <- data.table::setDT(arrow::read_parquet(arq_cnefe))
  setores <- data.table::setDT(arrow::read_parquet(arq_setores))

  # recupera info de area do setor (isso vai ser importante no passo de agregacao)
  temp_area <- readRDS("./data_raw/tracts_info.rds") |>
    dplyr::select(code_tract_2022, area_km2_2022) |>
    unique() |>
    data.table::setDT()

  # atualiza info de setores e traz as coordenadas ja ajustadas
  # lon/lat vem de identificar_setores(), nao de padronizar_cnefe(): la os pontos
  # que caiam fora do seu setor foram deslocados para a borda do poligono. enderecos
  # sem correspondencia em setores mantem a coordenada original de padronizacao.
  cnefe[
    setores,
    on = c(code_address = "code_address"),
    `:=`(cod_setor = i.code_sector, lon = i.lon, lat = i.lat, dist_metros = i.dist_metros)
  ]

  # dropa pontos a mais de 1 Km do seu setor
  cnefe <- cnefe[dist_metros < 1000]
  cnefe[, dist_metros := NULL]


  # traz info da area dps setores de 22
  cnefe[
    temp_area,
    on = c(cod_setor = "code_tract_2022"),
    area_km2 := i.area_km2_2022
  ]

  # # calcula area dos setores na unha
  # codigo_uf <- setores$code_sector[1] |> substr(1,2)
  #
  # setores2 <- duckspatial::ddbs_open_dataset(census_tracts_2022) |>
  #   dplyr::filter(code_state == codigo_uf) |>
  #   duckspatial::ddbs_transform("EPSG:4326") |>
  #   duckspatial::ddbs_area(new_column = "area_m2") |>
  #   duckspatial::ddbs_drop_geometry() |>
  #   dplyr::mutate(area_km2 = area_m2 / 1e6) |>
  #   dplyr::select(code_tract, area_km2) |>
  #   dplyr::collect()
  #
  # cnefe[
  #   setores2,
  #   on = c(cod_setor = "code_tract"),
  #   area_km2_unha := i.area_km2
  # ]
  #
  # summary(cnefe$area_km2)
  # summary(cnefe$area_km2_unha)

 #  cnefe_sem_area <- cnefe |>
 #    filter(is.na(area_km2_unha))
 #
 # cnefe_sem_area <- sf::st_as_sf(cnefe_sem_area, coords = c("lon", "lat"), crs = 4674)
 #
# mapview::mapview(cnefe_sem_area) + setoresg

  # mantemos apenas endereços com nv_geo_coord <= 4 OU nv_geo_coord 5 e 6 em
  # setores censitarios com area menor ou igual a 0.1 km2 (equivalente a uma
  # celula h3 res 9).
  # nv_geo_coord 5 representa uma localidade (similar a um bairro), e 6
  # representa um setor censitário (que pode ter dimensões gigantescas,
  # principalmente em áreas rurais, mais propensas a não ter endereços precisos
  # a nível de rua).

  cnefe <- cnefe[nv_geo_coord <= 4 | (nv_geo_coord %in% 5:6 & area_km2 <= 0.1)]

  # os filtros por caso dependem apenas de colunas do cnefe base, que não mudam
  # dentro do loop. calculamos as máscaras uma única vez aqui e as reutilizamos
  # nos 12 casos, em vez de repetir os mesmos grepl a cada iteração

  # para os casos de 1 a 4, o número é uma informação relevante. não queremos,
  # portanto, considerar endereços sem número, visto que não é garantido, por
  # exemplo, que dois endereços sem número no mesmo logradouro com mesmo cep e
  # bairro sejam de fato o mesmo endereço. podem ser, por exemplo, dois
  # endereços em extremos opostos da rua, mas igualmente sem número. logo,
  # nesses casos, removemos endereços sem número

  ok_numero <- !is.na(cnefe$numero)

  # de forma similar, para os casos de 1 a 8 o logradouro é uma informação
  # relevante. o CNEFE usa o nome "SEM DENOMINACAO" para identificar
  # logradouros sem um nome explícito. no entanto, podem existir vários
  # logradouros sem denominação em um mesmo município/bairro, então precisamos
  # removê-los quando o logradouro é uma variável de identificação relevante

  ok_logradouro <-
    !grepl("SEM DENOMINACAO", cnefe$nome_logradouro, fixed = TRUE) &
    !grepl("PROJETAD(A|O)", cnefe$nome_logradouro, perl = TRUE) &
    !grepl("PARTICULAR", cnefe$nome_logradouro, fixed = TRUE)

  # temos 12 possíveis casos de agregação. para cada um desses casos,
  # selecionamos as colunas que devem ser usadas e calculamos a média das
  # coordenadas usando essas colunas como grupos

  arqs_destino <- vector("character", length = 12)

  for (caso in 1:12) {
    cli::cli_progress_step(glue::glue("Agregando caso {caso}"))

    colunas_agregacao <- selecionar_colunas(caso)

    cnefe_filtrado <- data.table::copy(cnefe)

    # aplica as máscaras calculadas antes do loop (ver os comentários acima que
    # justificam cada uma): casos 1-4 exigem número, casos 1-8 exigem um
    # logradouro identificável

    if (caso <= 4) {
      cnefe_filtrado <- cnefe_filtrado[ok_numero & ok_logradouro]
    } else if (caso <= 8) {
      cnefe_filtrado <- cnefe_filtrado[ok_logradouro]
    }

    # agora fazemos a agregacao, de fato, usando as colunas selecionadas
    # anteriormente como grupos. o resumo espacial em duas etapas (INV-6) eh
    # calculado de forma vetorizada por resumo_espacial_vetorizado(): uma unica
    # chamada geodesica por etapa para todos os grupos, em vez de duas por grupo.

    cnefe_agregado <- agregar_grupos(cnefe_filtrado, colunas_agregacao, 0.95)

    # adiciona 5.8 (arredondando, 6) metros ao desvio calculado, baseado no
    # erro minimo do GPS usado pela equipe do CNEFE
    # fonte: https://biblioteca.ibge.gov.br/visualizacao/livros/liv102063.pdf

    cnefe_agregado[, desvio_metros := desvio_metros + 6L]

    # adicionamos coluna com o endereço completo, escrito por extenso. essa
    # informação é importante para que os usuários do geocodebr saibam o
    # endereço encontrado a partir do input

    adicionar_coluna_de_endereco(cnefe_agregado, colunas_agregacao)

    data.table::setcolorder(
      cnefe_agregado,
      c(colunas_agregacao, "endereco_completo", "n_casos", "lon", "lat")
    )

    # arredondar coordenadas para 6 casas decimais
    cnefe_agregado[, lat := round(lat, 6)]
    cnefe_agregado[, lon := round(lon, 6)]

    # sort rows. na.last = TRUE reproduz a ordem do dplyr::arrange() usado antes
    # (o default do data.table poe NA primeiro); ambos ordenam no locale C
    data.table::setorderv(cnefe_agregado, colunas_agregacao, na.last = TRUE)


    # removendo indice do datatable e convertendo pra dataframe, para diminuir o
    # tamanho do objeto final e evitar problemas na leitura do parquet

    data.table::setindex(cnefe_agregado, NULL)
    data.table::setDF(cnefe_agregado)

    schema_cnefe <- arrow::schema(
      estado = arrow::string(),
      municipio = arrow::string(),
      code_muni = arrow::int32(),
      localidade = arrow::string(),
      cep = arrow::string(),
      numero = arrow::int32(),
      logradouro = arrow::large_utf8(),
      endereco_completo = arrow::large_utf8(),
      n_casos = arrow::int32(),
      lon = arrow::float(),
      lat = arrow::float(),
      desvio_metros = arrow::int32(),
      cod_setor = arrow::int64(),
      n_setor = arrow::int32()
    )

    schema_arquivo <- schema_cnefe[
      c(
        colunas_agregacao,
        "endereco_completo",
        "n_casos",
        "lon",
        "lat",
        "desvio_metros",
        "cod_setor",
        "n_setor"
      )
    ]

    cnefe_agregado <- arrow::as_arrow_table(
      cnefe_agregado,
      schema = schema_arquivo
    )

    # arquivos são salvos em esquema particionado por estado, em pastas
    # nomeadas a partir do tipo de agregação. para nomear o tipo, usamos os
    # nomes das colunas usadas na agregação, apenas omitindo a coluna
    # "estado", presente em todas as agregações

    nome_agregacao <- setdiff(colunas_agregacao, "estado")
    nome_agregacao <- setdiff(nome_agregacao, "code_muni")
    nome_agregacao <- paste(nome_agregacao, collapse = "_")

    sigla_uf <- stringr::str_extract(arq_cnefe, "estado=[A-Z]{2}")
    sigla_uf <- sub("estado=", "", sigla_uf)

    dir_estado <- file.path(
      "./data/cnefe_agregados_particionados/2022",
      versao_dados,
      nome_agregacao,
      glue::glue("estado={sigla_uf}")
    )

    if (!dir.exists(dir_estado)) {
      dir.create(dir_estado, recursive = TRUE)
    }

    arq_destino <- file.path(dir_estado, "part-0.parquet")

    arrow::write_parquet(
      cnefe_agregado,
      arq_destino,
      compression = "zstd",
      compression_level = 22
    )

    arqs_destino[caso] <- arq_destino

    cli::cli_progress_done()
  }

  return(arqs_destino)
}

selecionar_colunas <- function(caso) {
  if (caso == 1) {
    c("estado", "municipio", "code_muni", "logradouro", "numero", "cep", "localidade")
  } else if (caso == 2) {
    c("estado", "municipio", "code_muni", "logradouro", "numero", "cep")
  } else if (caso == 3) {
    c("estado", "municipio", "code_muni", "logradouro", "numero", "localidade")
  } else if (caso == 4) {
    c("estado", "municipio", "code_muni", "logradouro", "numero")
  } else if (caso == 5) {
    c("estado", "municipio", "code_muni", "logradouro", "cep", "localidade")
  } else if (caso == 6) {
    c("estado", "municipio", "code_muni", "logradouro", "cep")
  } else if (caso == 7) {
    c("estado", "municipio", "code_muni", "logradouro", "localidade")
  } else if (caso == 8) {
    c("estado", "municipio", "code_muni", "logradouro")
  } else if (caso == 9) {
    c("estado", "municipio", "code_muni", "cep", "localidade")
  } else if (caso == 10) {
    c("estado", "municipio", "code_muni", "cep")
  } else if (caso == 11) {
    c("estado", "municipio", "code_muni", "localidade")
  } else if (caso == 12) {
    c("estado", "municipio", "code_muni")
  }
}

adicionar_coluna_de_endereco <- function(cnefe_agregado, colunas_agregacao) {
  # padrão de endereço completo:
  #   Av. Venceslau Brás, 72 - Botafogo, Rio de Janeiro - RJ, 22290-140
  #
  # então podemos pensar em 3 "campos":
  # logradouro com número - bairro com muni - estado com cep
  #
  # lembrando também que todos os nossos casos incluem ao menos estado e
  # município

  if (all(c("logradouro", "numero") %in% colunas_agregacao)) {
    cnefe_agregado[, .campo_log := paste0(logradouro, ", ", numero, " - ")]
  } else if ("logradouro" %in% colunas_agregacao) {
    cnefe_agregado[, .campo_log := paste0(logradouro, " - ")]
  } else {
    cnefe_agregado[, .campo_log := ""]
  }

  if ("localidade" %in% colunas_agregacao) {
    cnefe_agregado[, .campo_loc := paste0(localidade, ", ", municipio, " - ")]
  } else {
    cnefe_agregado[, .campo_loc := paste0(municipio, " - ")]
  }

  if ("cep" %in% colunas_agregacao) {
    cnefe_agregado[, .campo_est := paste0(estado, ", ", cep)]
  } else {
    cnefe_agregado[, .campo_est := estado]
  }

  cnefe_agregado[,
    endereco_completo := paste0(.campo_log, .campo_loc, .campo_est)
  ]

  cnefe_agregado[, c(".campo_log", ".campo_loc", ".campo_est") := NULL]

  invisible(cnefe_agregado[])
}


# agregacao por grupo ---------------------------------------------------------

# agrega cnefe_filtrado pelas colunas_agregacao e devolve uma linha por grupo com
# n_casos, lon, lat, desvio_metros, cod_setor e n_setor. equivale ao antigo bloco
#   cnefe_filtrado[, { resumo_espacial_duas_etapas(lon, lat, percentil); ... }, by = ]
# mas sem fechamento R por grupo: as duas chamadas a terra::distance() por grupo
# (~0,7 ms de custo fixo cada, com milhoes de grupos por caso) viraram uma chamada
# vetorizada de distancia_haversine() por etapa -- ver as notas em
# resumo_espacial_vetorizado().
agregar_grupos <- function(cnefe_filtrado, colunas_agregacao, percentil) {
  # id inteiro do grupo + ordenacao estavel: cada grupo fica contiguo e as linhas
  # mantem a ordem original dentro do grupo, da qual a acumulacao de mean() depende
  cnefe_filtrado[, gid := .GRP, by = colunas_agregacao]
  data.table::setorder(cnefe_filtrado, gid)

  # uma linha por grupo com as colunas de agregacao e n_casos (gid eh funcao das
  # colunas de agregacao, entao agrupar pelos dois nao muda os grupos)
  cnefe_agregado <- cnefe_filtrado[, .(n_casos = .N), by = c("gid", colunas_agregacao)]

  # coordenadas e desvio
  resumo <- resumo_espacial_vetorizado(cnefe_filtrado, percentil)
  cnefe_agregado[resumo, on = "gid", `:=`(lon = i.lon, lat = i.lat, desvio_metros = i.desvio)]

  # setores: unique() por (gid, cod_setor) conta NA como um valor distinto, como
  # unique(cod_setor) fazia dentro do grupo
  setores_grupo <- unique(cnefe_filtrado[, .(gid, cod_setor)])[,
    .(n_setores_grupo = .N, setor_unico = cod_setor[1L]),
    by = gid
  ]
  cnefe_agregado[setores_grupo, on = "gid", `:=`(
    # NA quando o grupo abrange mais de um setor censitário (INV-7)
    cod_setor = data.table::fifelse(i.n_setores_grupo == 1L, i.setor_unico, NA_real_),
    # cod_setor NA tem duas causas distintas e o consumidor precisa
    # diferenciar: n_setor > 1 = o grupo abrange mais de um setor (INV-7);
    # n_setor = 0 = nenhum ponto do grupo tem setor, porque identificar_setores()
    # rejeitou a atribuicao por estar a mais de 1 km do poligono.
    n_setor = data.table::fifelse(
      i.n_setores_grupo == 1L & is.na(i.setor_unico), 0L, i.n_setores_grupo
    )
  )]

  cnefe_agregado[, gid := NULL]
  cnefe_filtrado[, gid := NULL]

  cnefe_agregado[]
}

# resumo espacial em duas etapas (INV-6), vetorizado sobre todos os grupos de uma
# vez. recebe cnefe_filtrado com a coluna gid (grupos contiguos, ordem original
# dentro do grupo) e devolve uma linha por gid com lon, lat e desvio.
#
# notas numericas (em relacao a resumo_espacial_duas_etapas(), que usava terra):
# - base::mean() entre chaves {}: sem elas o data.table troca mean() pelo gmean()
#   do GForce, cuja ordem de acumulacao difere e muda o float escrito em ~1 a cada
#   40 mil valores (1 ULP que sobrevive ao round(, 6) e ao cast para float32);
# - quantile() de base por grupo, so nos grupos com mais de um ponto (~13 % dos
#   grupos): ~20 us por grupo, e sem reimplementar o tipo 7;
# - distancia_haversine() (esfera, R = 6 378 137 m) no lugar da geodesica WGS84 de
#   terra::distance(): decisao de 2026-12-04. a esfera superestima a geodesica em
#   ~0,3 % (mediana; max ~3,3 m em AC/RJ), abaixo do erro de GPS (>= 6 m) e da
#   precisao de desvio_metros (0,1 m), mas muda o valor escrito em ~10 % das linhas
#   e, nos grupos com ponto na borda do percentil 95, desloca lon/lat/desvio
#   (64 linhas em 11,3 M com |delta desvio| > 200 m no RJ). ganho: -23 % em
#   agregar_cnefe() no RJ (1229 s -> 942 s), mais em SP. terra::distance() devolve
#   o mesmo que geosphere::distGeo(); haversine e geosphere::distHaversine() sao
#   identicas entre si. detalhes em
#   quality_reports/issues/2026-12-04_optimisation-tier1/README.md.
# - max() por grupo (gmax) e ceiling() sao exatos.
resumo_espacial_vetorizado <- function(cnefe_filtrado, percentil, n_minimo_aparo = 20L) {
  tamanho <- cnefe_filtrado[, .(n = .N), by = gid]
  gid_multi <- tamanho[n > 1L, gid]

  # grupo de um unico ponto: dispersao zero, sem precisar calcular distancia
  singulares <- cnefe_filtrado[!gid %in% gid_multi, .(gid, lon, lat, desvio = 0L)]

  if (length(gid_multi) == 0L) {
    return(singulares)
  }

  pontos <- cnefe_filtrado[gid %in% gid_multi, .(gid, lon, lat)]

  # 1a etapa: centroide bruto e pontos dentro do percentil de distancia a ele
  centroide <- pontos[,
    { list(c_lon = base::mean(lon, na.rm = FALSE), c_lat = base::mean(lat, na.rm = FALSE)) },
    by = gid
  ]
  pontos[centroide, on = "gid", `:=`(c_lon = i.c_lon, c_lat = i.c_lat)]
  pontos[, dist := distancia_haversine(c_lat, c_lon, lat, lon)]

  # o aparo so se aplica a grupos com mais de n_minimo_aparo pontos (decisao de
  # 2026-12-05). o quantil tipo 7 em 0,95 fica abaixo do maximo sempre que
  # (n - 1) * 0,95 nao eh inteiro, entao em grupos pequenos ele descartava o ponto
  # mais distante mesmo sem outlier: com n = 2 o grupo colapsava em um dos dois
  # enderecos (desvio 0 -> 6 m) em 99,5 % dos casos no RJ, porque as distancias
  # ao centroide aritmetico diferem por fracoes de milimetro. com 20 pontos um
  # unico ponto ja eh 5 % do grupo; abaixo disso "descartar 5 %" nao tem sentido.
  pontos[tamanho, on = "gid", n := i.n]
  pontos[, limite := Inf]
  pontos[n > n_minimo_aparo,
    limite := quantile(dist, probs = percentil, names = FALSE, na.rm = FALSE),
    by = gid
  ]
  aparados <- pontos[dist <= limite, .(gid, lon, lat)]

  # 2a etapa: re-centroide no conjunto aparado e raio que cobre os pontos retidos
  resumo <- aparados[,
    { list(lon = base::mean(lon, na.rm = FALSE), lat = base::mean(lat, na.rm = FALSE)) },
    by = gid
  ]
  aparados[resumo, on = "gid", `:=`(m_lon = i.lon, m_lat = i.lat)]
  aparados[, dist := distancia_haversine(m_lat, m_lon, lat, lon)]
  # metros inteiros, arredondados para cima (issue #26, decisao 2026-12-05): o raio
  # declarado nunca fica abaixo da distancia real do ponto mais distante, entao
  # "todos os pontos retidos estao a ate desvio_metros do centroide" continua
  # verdadeiro. a casa decimal era ruido diante do piso de 6 m do GPS.
  desvio <- aparados[, .(desvio = as.integer(ceiling(max(dist, na.rm = FALSE)))), by = gid]
  resumo[desvio, on = "gid", desvio := i.desvio]

  data.table::rbindlist(list(singulares, resumo), use.names = TRUE)
}

# distancia de haversine em metros, elemento a elemento, na esfera de raio
# R = 6 378 137 m (raio equatorial do WGS84). forma asin: ~4x mais rapida que
# terra::distance(pairwise = TRUE) em 9 M pares e identica a forma atan2 ate 1e-9 m.
# pmin(a, 1) protege sqrt()/asin() de erro de arredondamento em pontos antipodais.
distancia_haversine <- function(lat_de, lon_de, lat_para, lon_para, raio = 6378137) {
  k <- pi / 180
  lat_de <- lat_de * k
  lat_para <- lat_para * k
  a <- sin((lat_para - lat_de) / 2)^2 +
    cos(lat_de) * cos(lat_para) * sin((lon_para - lon_de) * (k / 2))^2
  2 * raio * asin(sqrt(pmin(a, 1)))
}

# coordenada media -------------------------------------------------------------

# resumo espacial em duas etapas (INV-6), calculando as distâncias uma única vez.
# equivale a coord_media_duas_etapas(lon, lat, "lon") + (..., "lat") +
# desvio_duas_etapas(), que juntas repetiam 4x a mesma chamada geodésica e 3x o
# mesmo quantile sobre exatamente os mesmos pontos. as três funções continuam
# abaixo por serem a descrição legível das duas etapas.
resumo_espacial_duas_etapas <- function(lon, lat, percentil) {
  # grupo de um único ponto: dispersão zero, sem precisar calcular distância
  if (length(lon) == 1L) {
    return(list(lon = lon, lat = lat, desvio = 0))
  }

  pontos <- matrix(c(lon, lat), ncol = 2)
  centroide <- matrix(c(mean(lon), mean(lat)), ncol = 2)

  # 1a etapa: pontos dentro do percentil de distância ao centroide bruto
  dists <- terra::distance(centroide, pontos, lonlat = TRUE)
  esta_dentro_do_limite <- dists <= quantile(dists, probs = percentil, names = FALSE)

  lon_p95 <- lon[esta_dentro_do_limite]
  lat_p95 <- lat[esta_dentro_do_limite]

  media_lon <- mean(lon_p95)
  media_lat <- mean(lat_p95)

  # 2a etapa: re-centroide no conjunto aparado e raio que cobre os pontos retidos
  dists_p95 <- terra::distance(
    matrix(c(media_lon, media_lat), ncol = 2),
    matrix(c(lon_p95, lat_p95), ncol = 2),
    lonlat = TRUE
  )

  return(list(
    lon = media_lon,
    lat = media_lat,
    desvio = round(max(dists_p95), 1)
  ))
}

# df <- cnefe_filtrado[municipio == "PORTO VELHO" & logradouro == "AVENIDA PREFEITO CHIQUILITO ERSE" & numero == 5064 & cep == "76820-370" & localidade == "NOVA ESPERANCA"]
# lon <- df$lon
# lat <- df$lat
# coord_desejada <- "lon"
# percentil <- 0.95
coord_media_duas_etapas <- function(lon, lat, coord_desejada, percentil) {
  pontos <- matrix(c(lon, lat), ncol = 2)

  centroide <- matrix(c(mean(lon), mean(lat)), ncol = 2)

  dists <- terra::distance(centroide, pontos, lonlat = TRUE)

  limite_distancia <- quantile(dists, probs = percentil)

  esta_dentro_do_limite <- dists <= limite_distancia

  if (coord_desejada == "lat") {
    media_percentil <- mean(lat[esta_dentro_do_limite])
  } else {
    media_percentil <- mean(lon[esta_dentro_do_limite])
  }

  return(media_percentil)
}

# distance q cobre x% de todos pontos
distance_percentile <- function(lon_vec, lat_vec, percentile) {
  # lon_vec <- dt$lon
  # lat_vec <- dt$lat

  m <- matrix(c(lon_vec, lat_vec), ncol = 2)

  # get centroid
  centroid <- matrix(c(mean(lon_vec), mean(lat_vec)), ncol = 2)

  dist_m <- terra::distance(centroid, m, lonlat = T) |>
    quantile(percentile, names = FALSE) |>
    round(1)

  return(dist_m)
}

# df <- cnefe_filtrado[municipio == "PORTO VELHO" & logradouro == "AVENIDA PREFEITO CHIQUILITO ERSE" & numero == 5064 & cep == "76820-370" & localidade == "NOVA ESPERANCA"]
# lon <- df$lon
# lat <- df$lat
# coord_desejada <- "lon"
# percentil <- 0.95
desvio_duas_etapas <- function(lon, lat, percentil) {
  # calcula o raio que cobre todos os pontos no percential 95 de distância para
  # o centroide

  pontos <- matrix(c(lon, lat), ncol = 2)

  centroide <- matrix(c(mean(lon), mean(lat)), ncol = 2)

  dists <- terra::distance(centroide, pontos, lonlat = TRUE)

  limite_distancia <- quantile(dists, probs = percentil)

  esta_dentro_do_limite <- dists <= limite_distancia

  lon_p95 <- lon[esta_dentro_do_limite]
  lat_p95 <- lat[esta_dentro_do_limite]

  pontos_p95 <- matrix(c(lon_p95, lat_p95), ncol = 2)
  centroide_p95 <- matrix(c(mean(lon_p95), mean(lat_p95)), ncol = 2)

  dists_p95 <- terra::distance(centroide_p95, pontos_p95, lonlat = TRUE)
  dists_p95 <- round(max(dists_p95), 1)

  return(dists_p95)
}


# coordenada media com aproximacao linear do numero ----------------------------

# encontra coodenada media por aproximacao linear
get_aprox_coord <- function(numero_vec, coord) {
  # numero_vec = cnefe_filtrado$numero
  # coord = cnefe_filtrado$lat

  if (length(unique(numero_vec)) < 3) {
    return(mean(coord))
  }

  # create function
  f_coord <- approxfun(x = numero_vec, y = coord, method = "linear")

  # get median number
  mmin <- min(numero_vec)
  mmax <- max(numero_vec)
  mmedia <- median(mmin:mmax)

  # return coordinate
  return(f_coord(mmedia))
}

# coodenada media em duas etapas com aproximacao linear
mean_coord_2step_numero <- function(
  numero_vec,
  lon_vec,
  lat_vec,
  returned_coord,
  percentile
) {
  # lon_vec <- cnefe_filtrado$lon
  # lat_vec <- cnefe_filtrado$lat
  # numero_vec <- cnefe_filtrado$numero

  # se tem um unico ponto, entao retorna ele sem calcular distancia alguma
  if (length(lon_vec) == 1) {
    if (returned_coord == 'lat') {
      return(lat_vec)
    } else {
      return(lon_vec)
    }
  }

  # se todos pontos sao identicos, retorna o 1o
  if (returned_coord == 'lat' & all(lat_vec == lat_vec[1])) {
    return(lat_vec[1])
  }
  if (returned_coord == 'lon' & all(lon_vec == lon_vec[1])) {
    return(lon_vec[1])
  }

  # matrix de todos os pontos
  points_matrix <- matrix(c(lon_vec, lat_vec), ncol = 2)

  # get centroid
  # points_centroid <- matrix(c(mean(lon_vec), mean(lat_vec)), ncol = 2)
  lon_aprox <- get_aprox_coord(numero_vec, lon_vec)
  lat_aprox <- get_aprox_coord(numero_vec, lat_vec)
  points_centroid <- matrix(c(lon_aprox, lat_aprox), ncol = 2)

  # calcula distancias
  dist_vec <- terra::distance(points_centroid, points_matrix, lonlat = T)

  # identifica pontos que estao dentro da distancia p95
  dist_threshol_p95 <- quantile(dist_vec, probs = percentile, names = FALSE)
  dist_index <- dist_vec <= dist_threshol_p95

  if (returned_coord == 'lat') {
    coord <- lat_vec[dist_index]
  } else {
    coord <- lon_vec[dist_index]
  }

  # aprox linear
  numero_vec <- numero_vec[dist_index]
  coord_aprox <- get_aprox_coord(numero_vec, coord)

  return(coord_aprox)
}

# distance q cobre x% de todos pontos em duas etapas com aproximacao linear
distance_percentile_2step_numero <- function(
  numero_vec,
  lon_vec,
  lat_vec,
  percentile
) {
  # lon_vec <- cnefe_filtrado$lon
  # lat_vec <- cnefe_filtrado$lat
  # numero_vec <- cnefe_filtrado$numero

  # se tem um unico ponto, entao retorna ele sem calcular distancia algua
  if (length(lon_vec) == 1) {
    return(0)
  }

  # se todos pontos sao identicos, retorna o 1o
  if (all(lon_vec == lon_vec[1]) & all(lat_vec == lat_vec[1])) {
    return(0)
  }

  # matrix de todos os pontos
  points_matrix <- matrix(c(lon_vec, lat_vec), ncol = 2)

  # get centroid
  # points_centroid <- matrix(c(mean(lon_vec), mean(lat_vec)), ncol = 2)
  lon_aprox <- get_aprox_coord(numero_vec, lon_vec)
  lat_aprox <- get_aprox_coord(numero_vec, lat_vec)
  points_centroid <- matrix(c(lon_aprox, lat_aprox), ncol = 2)

  # calcula as distancias
  dist_vec <- terra::distance(points_centroid, points_matrix, lonlat = T)

  # identifica pontos que estao dentro da distancia p95
  dist_threshol_p95 <- quantile(dist_vec, probs = percentile, names = FALSE)
  dist_index <- dist_vec <= dist_threshol_p95

  lon_p95 <- lon_vec[dist_index]
  lat_p95 <- lat_vec[dist_index]
  num_vec_p95 <- numero_vec[dist_index]

  # matrix de pontos e centroid APENAS para pontos dentro da p95
  points_matrix_p95 <- matrix(c(lon_p95, lat_p95), ncol = 2)

  # points_centroid_p95 <- matrix(c(mean(lon_p95), mean(lat_p95)), ncol = 2)
  lon_p95 <- get_aprox_coord(num_vec_p95, lon_p95)
  lat_p95 <- get_aprox_coord(num_vec_p95, lat_p95)
  points_centroid_p95 <- matrix(c(lon_p95, lat_p95), ncol = 2)

  # calcula as distancias
  dist_m <- terra::distance(
    points_centroid_p95,
    points_matrix_p95,
    lonlat = T
  )

  # distancia do raio q cobre todos pontos p95
  dist_m <- round(max(dist_m), 1)

  return(dist_m)
}


# seleciona setor censitario ---------------------------------------------------

get_N_census_tracts <- function(code_tract_vec) {
  # code_tract_vec <- cnefe_filtrado$code_tract
  code_tract_vec <- unique(code_tract_vec)
  return(length(code_tract_vec))
}

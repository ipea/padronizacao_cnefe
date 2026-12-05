# codigo_uf <- tar_read(codigo_uf)[[1]]
# versao_dados <- tar_read(versao_dados)
padronizar_cnefe <- function(codigo_uf, versao_dados) {
  data.table::setDTthreads(1)
  
  colunas_a_manter <- c(
    "code_address", # identificador
    "code_state", # estado
    "code_muni", # municipio
    "code_sector", # setor censitario
    "cep", # cep
    "desc_localidade", # bairro, povoado, vila, etc
    "nom_tipo_seglogr", # tipo de logradouro
    "nom_titulo_seglogr", # titulo (e.g. general, papa, santa, etc)
    "nom_seglogr", # logradouro
    "num_adress", # numero
    "lon", # longitude
    "lat", # latituted
    "nv_geo_coord" # nivel de geocodificacao
  )

  # suprimindo warning:
  #   Potentially unsafe or invalid elements have been discarded from R metadata.
  #   ℹ Type: "externalptr"
  #   → If you trust the source, you can set `options(arrow.unsafe_metadata = TRUE)` to preserve them.

   cnefe <- suppressWarnings(
    ipeadatalake::ler_cnefe(
      ano = 2022,
      colunas = colunas_a_manter,
      verboso = FALSE
    )) |>
    dplyr::filter(code_state == codigo_uf) |>
    dplyr::rename(code_tract_cnefe = code_sector) |> 
    unique() # e os predios 6666


  # cnefe <- cnefe |>
  #   dplyr::filter(
  #     nv_geo_coord <= 4 |
  #       code_tract %in% tracts_aceitaveis
  #   )

  # se numero == 0, setar NA. mantemos como numerico, pois durante o processo de
  # geolocalizacao a interpolacao exige q a coluna seja numerica

  cnefe <- dplyr::mutate(
    cnefe,
    num_adress = ifelse(num_adress == 0, NA_integer_, num_adress)
  )

  # existem casos em que o titulo do logradouro é repetido no nome do
  # logradouro. isso acontece mesmo quando o título do logradouro tem até 3
  # palavras. só podemos juntar o nome com o titulo nos casos em que essa
  # repetição não ocorre
  #
  # o cnefe pode conter tambem linhas duplicadas. na tabela original, esses
  # registros servem pra indicar quando o mesmo endereco/estabelecimento pode
  # possuir finalidades diferentes (e.g. uma linha se refere ao endereço quando
  # usado como domicilio particular, outra ao endereço quando usado como
  # estabelecimento de saude). como no nosso caso essa diferenca nao importa,
  # mantemos apenas registros unicos.

  cnefe <- dplyr::mutate(
    cnefe,
    nwords_titulo = stringr::str_count(nom_titulo_seglogr, "\\S+")
  )

  cnefe <- suppressWarnings(dplyr::collect(cnefe))
  cnefe <- data.table::setDT(cnefe)

  # o datalake passou a guardar code_muni como string (mesma re-divulgacao do CNEFE
  # de 2024 que refez RO); o schema de saida e a agregacao esperam int32. 7 digitos.
  cnefe[, code_muni := as.integer(code_muni)]

  # a construcao do nome do logradouro abaixo eh uma funcao pura das tres strings
  # (tipo, titulo, nome) e de nwords_titulo, que deriva do titulo. o CNEFE tem
  # dezenas de milhoes de linhas mas poucas centenas de milhares de combinacoes
  # distintas, e stringr::word() custa ~20 us por linha: calculamos sobre as
  # combinacoes unicas e trazemos o resultado de volta por join. resultado
  # identico ao calculo linha a linha.
  chaves_logr <- unique(cnefe[,
    .(nom_tipo_seglogr, nom_titulo_seglogr, nom_seglogr, nwords_titulo)
  ])

  chaves_logr[nwords_titulo == 1, comeco_logr := stringr::word(nom_seglogr, 1, 1)]
  chaves_logr[nwords_titulo == 2, comeco_logr := stringr::word(nom_seglogr, 1, 2)]
  chaves_logr[nwords_titulo == 3, comeco_logr := stringr::word(nom_seglogr, 1, 3)]
  chaves_logr[nom_titulo_seglogr == comeco_logr, juntar := FALSE]
  chaves_logr[nwords_titulo == 0, juntar := FALSE]
  chaves_logr[is.na(juntar), juntar := TRUE]

  chaves_logr[,
    nome_logradouro := ifelse(
      juntar,
      paste(nom_titulo_seglogr, nom_seglogr),
      nom_seglogr
    )
  ]
  chaves_logr[, c("comeco_logr", "juntar") := NULL]

  # tambem pode acontecer do nome do logradouro incluir o tipo do logradouro.
  # dessa forma, fazemos um procedimento analogo ao feito acima, pra eliminar
  # eventuais redundâncias. no fim dessa sequência, atualizamos o nome do
  # logradouro para remover o tipo que estava embutido

  chaves_logr[, nwords_tipo := stringr::str_count(nom_tipo_seglogr, "\\S+")]

  chaves_logr[nwords_tipo == 1, comeco_logr := stringr::word(nome_logradouro, 1, 1)]
  chaves_logr[nwords_tipo == 2, comeco_logr := stringr::word(nome_logradouro, 1, 2)]
  chaves_logr[nwords_tipo == 3, comeco_logr := stringr::word(nome_logradouro, 1, 3)]
  chaves_logr[nwords_tipo == 4, comeco_logr := stringr::word(nome_logradouro, 1, 4)]
  chaves_logr[is.na(comeco_logr), comeco_logr := nome_logradouro]
  chaves_logr[nom_tipo_seglogr == comeco_logr, juntar := FALSE]
  chaves_logr[is.na(juntar), juntar := TRUE]

  chaves_logr[,
    logradouro := ifelse(
      juntar,
      paste(nom_tipo_seglogr, nome_logradouro),
      nome_logradouro
    )
  ]

  chaves_logr[
    juntar == FALSE,
    nome_logradouro := stringr::str_replace(
      nome_logradouro,
      pattern = paste0("^", nom_tipo_seglogr, " "),
      replacement = ""
    )
  ]

  chaves_logr[, c("nwords_tipo", "comeco_logr", "juntar") := NULL]

  # tipo de logradouro EDF (edificio) deve ficar vazio
  # cnefe[ logradouro %like% "EDF "]
  # camila, checar
  chaves_logr[, logradouro := stringr::str_replace(
    logradouro,
    pattern = "^EDF ",
    replacement = "")
  ]

  # camila, checar
  chaves_logr[, logradouro := enderecobr::padronizar_logradouros(logradouro)]

  # traz nome_logradouro e logradouro de volta para as linhas (NA casa com NA no
  # join do data.table, como no calculo linha a linha)
  cnefe[
    chaves_logr,
    on = c("nom_tipo_seglogr", "nom_titulo_seglogr", "nom_seglogr", "nwords_titulo"),
    `:=`(nome_logradouro = i.nome_logradouro, logradouro = i.logradouro)
  ]
  cnefe[, c("nom_titulo_seglogr", "nom_seglogr", "nwords_titulo") := NULL]

  # as demais padronizacoes do enderecobr tambem sao funcoes puras de uma coluna
  # e o pacote nao deduplica internamente: aplicamos aos valores unicos
  cnefe[,
    estado := padronizar_unicos(code_state, enderecobr::padronizar_estados, formato = "sigla")
  ]
  cnefe[, code_state := NULL]

  cnefe[, municipio := padronizar_unicos(code_muni, enderecobr::padronizar_municipios)]

  cnefe[, cep := padronizar_unicos(cep, enderecobr::padronizar_ceps)]

  # camila, checar
  cnefe[,
    numero := padronizar_unicos(num_adress, enderecobr::padronizar_numeros, formato = "integer")
  ]
  cnefe[, num_adress := NULL]

  data.table::setnames(
    cnefe,
    old = c("desc_localidade", "nom_tipo_seglogr"),
    new = c("localidade", "tipo_logradouro")
  )

  # camila, checar
  cnefe[, localidade := padronizar_unicos(localidade, enderecobr::padronizar_bairros)]

  # remove the last letter P from code_tract and convert to numeric
  cnefe[, code_tract_cnefe := stringr::str_remove(code_tract_cnefe, "P$")]
  cnefe[, code_tract_cnefe := as.numeric(code_tract_cnefe)]

  data.table::setcolorder(
    cnefe,
    c(
      "estado",
      "code_muni",
      "municipio",
      "localidade",
      "cep",
      "tipo_logradouro",
      "nome_logradouro",
      "numero",
      "logradouro",
      "lon",
      "lat",
      "code_address",
      "code_tract_cnefe",
      "nv_geo_coord"
    )
  )

  cnefe <- cnefe[order(municipio, logradouro, numero, cep, localidade)]

  # cnefe[ nome_logradouro %like% "SQS 308"]

  # removendo indice do datatable e convertendo pra dataframe, para diminuir o
  # tamanho do objeto final e evitar problemas na leitura do parquet

  data.table::setindex(cnefe, NULL)
  data.table::setDF(cnefe)

  schema_cnefe <- arrow::schema(
    estado = arrow::string(),
    code_muni = arrow::int32(),
    municipio = arrow::string(),
    localidade = arrow::string(),
    cep = arrow::string(),
    tipo_logradouro = arrow::string(),
    nome_logradouro = arrow::string(),
    numero = arrow::int32(),
    logradouro = arrow::large_utf8(),
    lon = arrow::float64(),
    lat = arrow::float64(),
    code_address = arrow::int32(),
    code_tract_cnefe = arrow::float64(),
    nv_geo_coord = arrow::int16()
  )

  cnefe_arrow <- arrow::as_arrow_table(cnefe, schema = schema_cnefe)

  dir_dados <- file.path("./data/cnefe_padrao_geocodebr")

  dir_ano <- file.path(dir_dados, "2022", versao_dados, "microdados")
  if (!dir.exists(dir_ano)) {
    dir.create(dir_ano, recursive = TRUE)
  }

  sigla_uf <- enderecobr::padronizar_estados(codigo_uf, formato = "sigla")

  dir_estado <- file.path(dir_ano, glue::glue("estado={sigla_uf}"))
  if (!dir.exists(dir_estado)) {
    dir.create(dir_estado)
  }

  arq_destino <- file.path(dir_estado, "part-0.parquet")

  arrow::write_parquet(cnefe_arrow, arq_destino)

  return(arq_destino)
}

# aplica uma funcao de padronizacao do enderecobr aos valores unicos de x e devolve
# o resultado alinhado a x. match() casa NA com NA, entao linhas com NA recebem o
# mesmo valor que receberiam no calculo linha a linha.
padronizar_unicos <- function(x, fun, ...) {
  valores_unicos <- unique(x)
  fun(valores_unicos, ...)[match(x, valores_unicos)]
}

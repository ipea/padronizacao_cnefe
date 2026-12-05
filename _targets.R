suppressPackageStartupMessages({
  library(targets)
  library(tarchetypes)
  library(crew)
  library(mirai)
})

# numero fixo de workers. freeCores() depende da carga da maquina no momento em que
# _targets.R eh lido, entao o mesmo pipeline roda com um controller diferente a cada
# execucao -- inclusive com 0 ou 1 worker quando a maquina esta ocupada.
ncores <- floor(.40 * parallelly::freeCores()[1])
# ncores <- 2  # limitado temporariamente para evitar rate-limit do FTP IBGE

options(
  "piggyback.verbose" = TRUE,
  "targets.verbose" = TRUE,
  "targets.max_n_threads" = ncores
)

# Set target options: ----------------------------------------------------------
tar_option_set(
  format = "rds",
  memory = "transient",
  garbage_collection = TRUE,
  controller = crew_controller_local(
    workers = ncores,
    # a biblioteca do renv fica em L: (rede) e carregar os ~20 pacotes do worker leva
    # ~35s com a maquina ociosa -- acima do default de 30s. Com 30s o crew declara todo
    # worker como "crashed" antes de ele conseguir conectar no dispatcher, relanca outro,
    # e nunca mata o orfao: 500+ processos Rscript presos e o pipeline travado.
    seconds_launch = 300
    #,options_local = crew_options_local(log_directory = "./logs/crew_workers")
  ),
  storage = "worker" ,
  retrieval = "worker",
  trust_timestamps = TRUE,
  # error = "null",

  # Packages essentials --------------------------------------------------------
  packages = c('arrow',
               'ipeadatalake',
               'curl',
               'readxl',
               'crew',
               'data.table',
               'remotes',
               'dplyr',
               'duckdb',
               'duckspatial',
               'geobr',
               'sfheaders',
               'sf',
               'lwgeom',
               'mirai',
               'parallelly',
               'piggyback',
               'purrr',
               'rlang',
               'stringi',
               'stringr',
               'mapview',
               'tarchetypes',
               'terra',
               'visNetwork'
               )
  )

# invisible(lapply(packages, library, character.only = TRUE))


tar_source("./R")

list(
  tar_target(
    name = versao_dados,
    command = "v0.6.0",
    deployment = "main"
    ),

  # UFs em ordem decrescente de tamanho (populacao 2022, proxy do numero de
  # enderecos), nao na ordem IBGE: o crew despacha os branches nesta ordem, e com
  # SP na 20a posicao o fim da rodada ficava com SP sozinho em um worker (~1 h de
  # agregacao com os demais ociosos). Os nomes dos branches dependem do valor, nao
  # da posicao, entao reordenar nao invalida branches ja calculados.
  tar_target(
    name = codigo_uf,
    c(35L, 31L, 33L, 29L, 43L, 41L, 23L, 26L, 52L, 15L, 42L, 21L, 53L, 32L,
      25L, 24L, 22L, 13L, 51L, 50L, 27L, 28L, 11L, 17L, 16L, 12L, 14L),
    deployment = "main"
  ),

  # download da malha de setores de 2022
  tar_target(
    name = census_tracts_2022,
    command = download_census_tracts(2022),
    format = "file"
  ),

  # historico de formacao dos setores (IBGE): liga cada setor publicado de 2022 ao
  # seu codigo preliminar de 2022 e ao de 2010. xlsx gitignored, parquet versionado.
  tar_target(
    name = historico_setores,
    command = download_historico_setores(),
    format = "file",
    deployment = "main"
  ),

  # identifica o setor censitario ao qual cada endereco pertence
  tar_target(
    name = identificacao_setor,
    command = identificar_setores(codigo_uf, census_tracts_2022, historico_setores),
    pattern = map(codigo_uf),
    format = "file"
  ),

  # padroniza cnefe com enderecobr
  tar_target(
    name = padronizacao,
    command = padronizar_cnefe(codigo_uf, versao_dados),
    pattern = map(codigo_uf),
    format = "file"
  ),

  # agrega cnefe para gerar as varias tabelas do geocodebr para cada uf
  tar_target(
    name = agregacao,
    command = agregar_cnefe(padronizacao, identificacao_setor, versao_dados),
    pattern = map(padronizacao, identificacao_setor),
    format = "file"
  ),

  # junta tabela do estados para ter tabelas nacionais
  tar_target(
    name = uniao_agregados,
    command = unir_cnefe_agregado(agregacao, versao_dados),
    format = "file",
    deployment = "main"
  )
  #,
  ## publica dados no release
  # tar_target(
  #   name = upload,
  #   command = upload_arquivos(uniao_agregados, versao_dados),
  #   deployment = "main"
  # )
)

# check errors
# targets::tar_meta(fields = error, complete_only = TRUE) |> View()


# census_tracts_2022 <- tar_read(census_tracts_2022)
# lapply(
#   X= tar_read(codigo_uf),
#   FUN = function(x){
#
#     message(x)
#     identificar_setores(x, census_tracts_2022, historico_setores)
#
#   }
# )

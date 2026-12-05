# tabela do IBGE que liga cada setor publicado de 2022 aos seus codigos anteriores:
# preliminar de 2022, intermediario de 2022 e 2010. eh ela que resolve os codigos de
# setor do CNEFE que nao existem na malha publicada -- sao codigos PRELIMINARES de
# 2022, nao de 2010 (issue #28).
# fonte: https://geoftp.ibge.gov.br/organizacao_do_territorio/malhas_territoriais/malhas_de_setores_censitarios__divisoes_intramunicipais/censo_2022/Historico_formacao_Setores_Censitarios_2010_2022.xlsx
download_historico_setores <- function() {

  data.table::setDTthreads(1)

  url <- paste0(
    "https://geoftp.ibge.gov.br/organizacao_do_territorio/malhas_territoriais/",
    "malhas_de_setores_censitarios__divisoes_intramunicipais/censo_2022/",
    "Historico_formacao_Setores_Censitarios_2010_2022.xlsx"
  )

  dir_destino <- "./data_raw"
  if (!dir.exists(dir_destino)) dir.create(dir_destino, recursive = TRUE)

  arq_xlsx    <- file.path(dir_destino, "Historico_formacao_Setores_Censitarios_2010_2022.xlsx")
  arq_parquet <- file.path(dir_destino, "crosswalk_setores_2010_2022.parquet")

  # o xlsx tem 83 MB e eh gitignored; o parquet derivado eh pequeno e versionado.
  # baixa so quando o xlsx nao esta no disco. curl_download() grava em <arq>.tmp e
  # renomeia ao terminar, entao um download interrompido nao vira arq_xlsx.
  if (!file.exists(arq_xlsx)) {
    cli::cli_progress_step("Baixando historico de formacao dos setores censitarios (IBGE)")
    max_tentativas <- 5L
    ultimo_erro <- NA_character_
    for (tentativa in seq_len(max_tentativas)) {
      resultado <- tryCatch(
        {
          curl::curl_download(
            url, arq_xlsx, quiet = TRUE,
            # sem isso uma conexao parada trava o target para sempre
            handle = curl::new_handle(connecttimeout = 30, low_speed_limit = 1000,
                                      low_speed_time = 60)
          )
          NULL
        },
        error = function(e) conditionMessage(e)
      )
      if (is.null(resultado)) break
      ultimo_erro <- resultado
      cli::cli_inform("tentativa {tentativa} falhou: {ultimo_erro}")
      if (tentativa < max_tentativas) Sys.sleep(10 * tentativa)
    }
    if (!file.exists(arq_xlsx)) {
      # sem rede para o IBGE, o parquet versionado no repo basta para identificar_setores()
      if (file.exists(arq_parquet)) {
        cli::cli_warn(c(
          "download do historico do IBGE falhou: {ultimo_erro}",
          "i" = "usando o crosswalk versionado em {arq_parquet}"
        ))
        cli::cli_progress_done()
        return(arq_parquet)
      }
      stop("erro: nao foi possivel baixar o historico de setores do IBGE: ", ultimo_erro)
    }
    cli::cli_progress_done()
  }

  cli::cli_progress_step("Lendo o xlsx e gravando o crosswalk em parquet")

  # col_types = "text" para nao perder digitos: os codigos tem 15 digitos e o
  # readxl os leria como double com notacao cientifica na impressao, mas o
  # as.numeric abaixo eh exato (15 digitos < 2^53). numerico, e nao character,
  # porque identificar_setores() compara com code_sector numerico.
  historico <- tryCatch(
    readxl::read_excel(arq_xlsx, sheet = 1, col_types = "text"),
    error = function(e) {
      # o download eh pulado quando o arquivo existe, entao um xlsx corrompido falharia
      # em toda execucao -- mas um erro de leitura tambem pode ser transitorio (arquivo
      # aberto no Excel, falta de memoria). nao apaga por conta propria: diz o que fazer.
      stop("erro ao ler o xlsx do IBGE: ", conditionMessage(e),
           "\nse o arquivo estiver corrompido, apague ", arq_xlsx, " e rode de novo para baixar")
    }
  )
  data.table::setDT(historico)

  # a coluna do codigo publicado tem cedilha e til no nome; localiza por prefixo
  # para nao depender do encoding do arquivo-fonte
  col_pub <- grep("^GEOCODIGO_2022_DIVULGA", names(historico), value = TRUE)
  if (length(col_pub) != 1L) stop("erro: coluna GEOCODIGO_2022_DIVULGACAO nao encontrada")
  faltam <- setdiff(c("GEOCODIGO_2022_PRELIMINAR", "GEOCODIGO_2010"), names(historico))
  if (length(faltam) > 0) {
    stop("erro: coluna(s) ausente(s) no historico: ", paste(faltam, collapse = ", "))
  }

  cross_walk <- data.table::data.table(
    code_tract_2022            = as.numeric(historico[[col_pub]]),
    code_tract_2022_preliminar = as.numeric(historico[["GEOCODIGO_2022_PRELIMINAR"]]),
    code_tract_2010            = as.numeric(historico[["GEOCODIGO_2010"]])
  )
  cross_walk <- unique(cross_walk)

  n_na <- sum(is.na(cross_walk$code_tract_2022)) + sum(is.na(cross_walk$code_tract_2022_preliminar))
  if (n_na > 0) {
    stop("erro: ", n_na, " codigo(s) publicado(s) ou preliminar(es) ausente(s) no historico")
  }
  # codigos de setor tem 15 digitos; outra coisa indica leitura ou conversao errada
  digitos <- nchar(sprintf("%.0f", c(cross_walk$code_tract_2022, cross_walk$code_tract_2022_preliminar)))
  if (any(digitos != 15L)) stop("erro: codigo de setor sem 15 digitos no historico")

  data.table::setDF(cross_walk)
  arrow::write_parquet(cross_walk, sink = arq_parquet)

  cli::cli_progress_done()

  # devolve so o parquet, em todos os caminhos: o xlsx eh cache (gitignored) e, se
  # entrasse no hash do target, a disponibilidade da rede mudaria o conjunto de
  # arquivos devolvido e invalidaria identificacao_setor inteiro sem mudanca de dados
  return(arq_parquet)
}

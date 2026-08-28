# arqs_agregados <- tar_read(agregacao)
# versao_dados <- tar_read(versao_dados)
unir_cnefe_agregado <- function(arqs_agregados, versao_dados) {

  tmpdb <- tempfile(fileext = ".duckdb")
  con <- duckdb::dbConnect(duckdb::duckdb(), dbdir = tmpdb)
  on.exit(duckdb::dbDisconnect(con), add = TRUE)

  n <- DBI::dbExecute(
    con,
    glue::glue("SET threads TO {getOption('targets.max_n_threads')};")
  )

  tipos_agr <- unique(basename(dirname(dirname(arqs_agregados))))

  arqs_tipo <- lapply(
    tipos_agr,
    function(tipo) {
      cli::cli_progress_step(glue::glue("Agregando caso {tipo}"))

      # lista arquivos
      arqs <- grepv(glue::glue("\\/{tipo}\\/"), arqs_agregados)
      lista_arqs <- paste(glue::glue("'{arqs}'"), collapse = ", ")

      # checa quais colunas estao presentes
      f1 <- arqs[[1]]
      cols <- DBI::dbGetQuery(
        con,
        glue::glue("DESCRIBE SELECT * FROM READ_PARQUET('{f1}');")
      )$column_name

      # colunas para dar sort
      order_cols <- intersect(
        c("estado", "municipio", "logradouro", "numero", "cep", "localidade"),
        cols
      )

      # o sorting é descendente para estado. Isso porque os estados maiores/mais
      # populosos começam com lestras finais do alfabeto (com algumas exceções)
      order_sql <- paste(
        ifelse(order_cols == "estado",
               "estado DESC",
               paste0(order_cols, " ASC")),
        collapse = ", "
      )

      # query de leituras de todos os parquets e sorting de linhas pelas colunas-chave
      query <- glue::glue(
        "CREATE OR REPLACE TABLE agr AS
          SELECT *
          FROM READ_PARQUET([{lista_arqs}])
          ORDER BY {order_sql};"
          )

      n <- DBI::dbExecute(conn = con, query)

      dir_agr <- file.path(
        "./data/cnefe_final_agregado_geocodebr/2022",
        versao_dados
      )

      if (!dir.exists(dir_agr)) {
        dir.create(dir_agr, recursive = TRUE)
      }

      arq_destino <- file.path(dir_agr, glue::glue("{tipo}.parquet"))

      n <- DBI::dbExecute(
        con,
        glue::glue(
          "COPY
            (SELECT * FROM agr)
            TO '{arq_destino}'
            (FORMAT parquet, COMPRESSION zstd, COMPRESSION_LEVEL 20);"
        )
      )

      cli::cli_progress_done()

      return(arq_destino)
    }
  )

  arqs_tipo <- unlist(arqs_tipo)

  return(arqs_tipo)
}

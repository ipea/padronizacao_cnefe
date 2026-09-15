# Pontos do CNEFE que caem fora do setor censitário atribuído


Este documento **é** a análise: o código que produz os números está
embutido abaixo e roda no render. Não existe script separado nem tabela
copiada à mão, de modo que texto e resultado não podem sair de
sincronia.

## O problema

`identificar_setores()` atribui um setor censitário de 2022 a cada
endereço do CNEFE em cinco tentativas sucessivas, e nem todas garantem
contenção geométrica:

- **tentativas 1 e 2** herdam o código de setor declarado pelo próprio
  CNEFE, nunca verificado contra a geometria;
- **tentativa 5** atribui o setor *mais próximo* dentro do município,
  isto é, por proximidade e não por contenção;
- **tentativa 4** é a única que atribui por contenção (`ST_Within`) e,
  por construção, não pode produzir ponto fora.

O resultado é que parte dos endereços termina com um `code_sector` cujo
polígono não contém o ponto. Este documento mede quantos são, a que
distância estão, e como isso varia por `nv_geo_coord` e pela origem do
setor.

## A medição

A medição **reaproveita a função de produção** com o teto de distância
desligado, para que toda distância seja registrada e nenhum ponto seja
rejeitado. Reaproveitar em vez de reescrever é deliberado: se a medição
divergisse da produção, o documento deixaria de descrever o pipeline
real.

O chunk abaixo é o cálculo inteiro. Ele é **cacheado**: editar o texto
deste relatório não recomputa os ~106 milhões de pontos; mudar o código
do chunk invalida o cache automaticamente.

``` r
source(file.path(REPO, "R/identificacao_setor.R"))

# bins log-espacados de 1 mm a 100 km, 20 por decada. somar histogramas entre UFs
# eh exato, o que evita guardar ~10^8 distancias so para desenhar uma densidade.
BINS <- 10^seq(-3, 5, by = 0.05)

# a funcao de producao recebe um teto; aqui queremos medicao pura, sem politica.
# numero finito enorme em vez de Inf porque o valor vai interpolado no SQL e o
# duckdb nao aceita o literal `Inf`.
SEM_TETO <- 1e12

# --- cobertura: descoberta, nunca presumida ---------------------------------
descobrir_ufs <- function() {
  todas <- enderecobr::codigos_estados
  todas$sigla <- enderecobr::padronizar_estados(todas$codigo_estado, formato = "sigla")
  todas$codigo_estado <- as.integer(todas$codigo_estado)

  arq_rel <- list.files(DIR_REL, pattern = "[.]parquet$", full.names = TRUE)
  uf_rel  <- as.integer(substr(basename(arq_rel), 1, 2))
  sigla_pad <- sub("^estado=", "", basename(list.dirs(DIR_PAD, recursive = FALSE)))

  todas$disponivel <- todas$codigo_estado %in% uf_rel & todas$sigla %in% sigla_pad
  todas
}

# --- uma UF por vez: mede, agrega, descarta os pontos ------------------------
medir_uf <- function(codigo_uf, sigla) {
  rel <- arrow::read_parquet(
    file.path(DIR_REL, sprintf("%d_%s.parquet", codigo_uf, sigla))
  )
  pad <- unique(arrow::read_parquet(
    file.path(DIR_PAD, sprintf("estado=%s", sigla), "part-0.parquet"),
    col_select = c("code_address", "lon", "lat", "nv_geo_coord")
  ))

  # mede contra a atribuicao ORIGINAL: quando o setor foi rejeitado por distancia,
  # o codigo descartado sobrevive em code_sector_rejeitado. sem isso a medicao
  # ficaria posterior a politica e subestimaria o problema.
  rel[["code_sector"]] <- data.table::fifelse(
    is.na(rel[["code_sector"]]), rel[["code_sector_rejeitado"]], rel[["code_sector"]]
  )
  # rel tambem traz lon/lat JA AJUSTADOS pelo snap; descartamos para medir a
  # partir da coordenada ORIGINAL, senao o deslocamento mediria zero.
  rel <- rel[, c("code_address", "code_sector", "step")]

  df <- dplyr::left_join(rel, pad, by = "code_address")
  df <- df[!is.na(df$lon), ]

  setores <- duckspatial::ddbs_open_dataset(MALHA) |>
    dplyr::filter(code_state == codigo_uf) |>
    duckspatial::ddbs_collect()

  con <- duckspatial::ddbs_create_conn("tempdir")
  on.exit(duckdb::dbDisconnect(con), add = TRUE)
  duckspatial::ddbs_write_table(con, setores, "setores", overwrite = TRUE, quiet = TRUE)

  res <- suppressWarnings(
    ajustar_pontos_fora_do_setor(df, con, "setores", dist_max_metros = SEM_TETO)
  )
  res <- data.table::as.data.table(res)
  res[, uf := sigla]
  res[, origem_setor := data.table::fifelse(step %in% 1:2, "original", "corrigido")]
  res[]
}

ufs  <- descobrir_ufs()
disp <- ufs[ufs$disponivel, ]

lista_resumo <- vector("list", nrow(disp))
lista_hist   <- vector("list", nrow(disp))

for (i in seq_len(nrow(disp))) {
  res <- medir_uf(disp$codigo_estado[i], disp$sigla[i])

  lista_resumo[[i]] <- res[, .(
    n_pontos    = .N,
    n_fora      = sum(ajustado, na.rm = TRUE),
    n_acima_1km = sum(dist_metros > 1000, na.rm = TRUE)
  ), by = .(uf, nv_geo_coord, step, origem_setor)]

  fora <- res[ajustado == TRUE & dist_metros > 0]
  if (nrow(fora) > 0) {
    idx <- findInterval(fora[["dist_metros"]], BINS)
    idx[idx < 1L] <- 1L          # abaixo de 1 mm cai no primeiro bin
    fora[, bin := BINS[idx]]
    lista_hist[[i]] <- fora[, .(n = .N), by = .(uf, nv_geo_coord, origem_setor, bin)]
  }
  rm(res, fora); invisible(gc())
}

resumo <- rbindlist(lista_resumo)
hist   <- rbindlist(lista_hist)
cob    <- as.data.table(ufs)[, .(codigo_estado, sigla, disponivel)]
```

> **Cobertura: 27 de 27 UFs — nacional e completa.** Os números abaixo
> valem para o país inteiro.

## Resumo

De **106.396.899** endereços medidos, **9.221.535** (8.67%) caem
**fora** do polígono do setor censitário que lhes foi atribuído.

| Métrica              | Valor       |
|:---------------------|:------------|
| Endereços medidos    | 106.396.899 |
| Fora do setor        | 9.221.535   |
| % fora               | 8.67%       |
| Mediana da distância | 3.5 m       |
| p90 da distância     | 20.0 m      |
| p99 da distância     | 223.9 m     |
| Acima de 1 km        | 6.797       |

Os quantis vêm do histograma log-binado, logo têm a resolução do bin (20
bins por década, ~12 % de largura relativa).

## Resultados por `nv_geo_coord`

| nv_geo_coord | endereços  | fora      | % fora |
|-------------:|:-----------|:----------|:-------|
|            1 | 99.267.930 | 8.259.610 | 8.32%  |
|            2 | 6.035.883  | 799.627   | 13.25% |
|            3 | 739.318    | 158.099   | 21.38% |
|            4 | 330.347    | 2.382     | 0.72%  |
|            5 | 9.048      | 1.510     | 16.69% |
|            6 | 14.373     | 307       | 2.14%  |

O repositório documenta apenas dois níveis (`R/agregacao.R:62-68`): **5
= localidade** (semelhante a bairro) e **6 = setor censitário**. Os
níveis 1–4 são mais precisos; a definição está na documentação do CNEFE
e não é reproduzida aqui para não inventar semântica.

**O nível mais problemático é o 3, com 21.38% dos pontos fora do setor**
— acima da média de 8.67%. Os níveis 5 e 6, embora conceitualmente os
mais interessantes, somam apenas 0.02 % dos endereços e não dominam o
quadro nacional.

O padrão que **atravessa todos os níveis** é a origem do setor: a taxa
de “fora” é bem maior quando o código vem do CNEFE (9.15% no conjunto)
do que quando o pipeline o recuperou geometricamente (2.72%). É o mesmo
achado da tabela por `step`, por outro ângulo.

O nível 6 mantém o argumento mais limpo, ainda que em magnitude pequena.
Um ponto de nível 6 **é** o centróide do próprio setor, logo deveria
estar dentro dele por construção. Ele aparece fora em 2.45% dos casos
quando o setor é o declarado pelo CNEFE e em **0.00%** quando o setor
foi recuperado pelo pipeline. Um ponto não pode estar fora do centróide
de si mesmo: essa diferença mede **código de setor errado**, não
coordenada imprecisa.

> **Nota de escala.** Uma versão anterior deste documento, rodada só com
> RO, AC, AM, RR e PA, apontava o nível 5 como o grande destaque (quase
> metade dos pontos fora). Isso **não se sustenta nacionalmente**:
> aquelas cinco UFs não eram representativas.

## Resultados por tentativa (`step`)

| step | origem do setor | endereços  | fora      | % fora  |
|-----:|:----------------|:-----------|:----------|:--------|
|    1 | original        | 97.948.430 | 8.971.695 | 9.16%   |
|    2 | original        | 524.655    | 34.287    | 6.54%   |
|    3 | corrigido       | 4.228.504  | 215.448   | 5.10%   |
|    4 | corrigido       | 3.695.205  | 0         | 0.00%   |
|    5 | corrigido       | 105        | 105       | 100.00% |

**Dois controles estruturais, ambos confirmados.** O step 4 atribui por
contenção, então tem de dar 0 % fora — medido: **0 pontos fora**.
Confere. No extremo oposto, o step 5 dá **100 % fora**, e isso também é
esperado por construção: ele só roda para pontos que não caíram em
polígono nenhum. Os dois números testam a medição, não são achado sobre
os dados.

## Cruzamento `nv_geo_coord` × origem do setor

| nv_geo_coord | % fora (setor original) | % fora (setor corrigido) |
|-------------:|:------------------------|:-------------------------|
|            1 | 8.79%                   | 2.69%                    |
|            2 | 13.56%                  | 3.60%                    |
|            3 | 21.86%                  | 6.74%                    |
|            4 | 0.70%                   | 1.21%                    |
|            5 | 19.43%                  | 3.83%                    |
|            6 | 2.45%                   | 0.00%                    |

## Resultados por UF

| UF  | endereços  | fora      | acima de 1 km | % fora |
|:----|:-----------|:----------|:--------------|:-------|
| RJ  | 8.887.214  | 1.327.069 | 191           | 14.93% |
| SP  | 22.647.398 | 3.076.738 | 22            | 13.59% |
| ES  | 2.146.959  | 247.736   | 11            | 11.54% |
| MG  | 11.510.900 | 1.125.701 | 631           | 9.78%  |
| AM  | 1.567.683  | 143.879   | 180           | 9.18%  |
| BA  | 8.528.506  | 680.821   | 1.109         | 7.98%  |
| CE  | 4.537.155  | 347.142   | 15            | 7.65%  |
| PE  | 4.897.781  | 361.490   | 232           | 7.38%  |
| AL  | 1.561.633  | 114.404   | 49            | 7.33%  |
| SE  | 1.178.377  | 69.910    | 2             | 5.93%  |
| RS  | 6.145.488  | 352.870   | 187           | 5.74%  |
| DF  | 1.307.955  | 73.606    | 0             | 5.63%  |
| PA  | 3.648.688  | 201.311   | 451           | 5.52%  |
| SC  | 4.030.336  | 201.107   | 267           | 4.99%  |
| PB  | 2.114.727  | 102.251   | 6             | 4.84%  |
| MA  | 3.086.449  | 146.004   | 393           | 4.73%  |
| PR  | 5.874.384  | 250.847   | 812           | 4.27%  |
| RN  | 1.777.092  | 75.431    | 84            | 4.24%  |
| GO  | 3.785.317  | 158.684   | 660           | 4.19%  |
| AC  | 373.843    | 11.183    | 59            | 2.99%  |
| RR  | 249.268    | 7.282     | 959           | 2.92%  |
| PI  | 1.705.548  | 44.899    | 120           | 2.63%  |
| AP  | 299.812    | 7.742     | 16            | 2.58%  |
| RO  | 459.607    | 10.302    | 84            | 2.24%  |
| MT  | 1.863.832  | 41.079    | 163           | 2.20%  |
| TO  | 784.980    | 15.134    | 46            | 1.93%  |
| MS  | 1.425.967  | 26.913    | 48            | 1.89%  |

## Distribuição da distância

![](pontos-fora-do-setor_files/figure-commonmark/fig-1.png)

## Consequência conhecida: interação com o filtro INV-9

Quando o setor é descartado (`code_sector = NA`, política acima de 1 km)
não existe `area_km2`, e o filtro de qualidade de coordenada em
`R/agregacao.R:70` —

``` r
cnefe[nv_geo_coord <= 4 | (nv_geo_coord %in% 5:6 & area_km2 <= 0.1)]
```

— avalia `NA` para os níveis 5 e 6, e o `data.table` **descarta** a
linha.

No país, 6.797 pontos estão acima de 1 km e têm o setor rejeitado.
Desses, **235** são de `nv_geo_coord` 5 ou 6 e portanto **somem da
agregação** — e 214 deles são de nível 6, justamente o caso em que “fora
do setor” significa código errado. Os demais 6.562 sobrevivem e agregam
com `cod_setor` `NA`. O descarte é defensável — coordenada imprecisa
**e** setor rejeitado — mas é efeito colateral de propagação de `NA`,
não escolha explícita no código.

## Como reproduzir

``` bash
quarto render quality_reports/issues/2026-09-10_pontos-fora-do-setor/pontos-fora-do-setor.qmd
```

Um comando só: a medição está neste documento. Ele lê **apenas**
parquets já gravados em `data/`, não acessa a rede do IPEA e não roda o
pipeline — mas exige que `census_tracts_2022`, `padronizacao` e
`identificacao_setor` já tenham rodado para as UFs de interesse.
`agregacao` e `uniao_agregados` **não** são necessários.

O chunk `medicao` é cacheado: para forçar recálculo, apague
`pontos-fora-do-setor_cache/`.

## Limitações

- Cobertura de 27 de 27 UFs (ver aviso no topo).
- Malha de setores conferida no render: **468.097 linhas para 468.097
  setores distintos** — uma linha por setor, como deve ser. Até
  2026-09-10 a malha trazia 472.778 linhas para os mesmos 468.097
  setores (914 setores multipart divididos por parte); a correção do
  `geobr` eliminou isso. De todo modo a medição dissolve as partes por
  `code_tract` antes de testar contenção, então o resultado não dependia
  dessa correção.
- A comparação “antes e depois da malha corrigida” foi feita apenas nas
  5 UFs do Norte (2026-09-10), onde as contagens ficaram idênticas.
  **Não** foi refeita nacionalmente.
- Quantis vindos do histograma log-binado, não das distâncias brutas.
- `versao_dados` = v0.5.0.

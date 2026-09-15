# Como o setor censitário foi atribuído a cada endereço do CNEFE


Este documento **é** a análise: o código que produz os números roda no
render, e não há tabela copiada à mão. Companheiro de
[`pontos-fora-do-setor`](../2026-09-10_pontos-fora-do-setor/pontos-fora-do-setor.md),
que mede a *qualidade* da atribuição; aqui medimos a *origem* dela.

## A pergunta

`identificar_setores()` tenta cinco caminhos sucessivos para descobrir a
que setor censitário de 2022 pertence cada endereço do CNEFE. Cada
endereço é resolvido pelo **primeiro** caminho que funciona, e o caminho
usado fica registrado na coluna `step`. A pergunta deste relatório é
simples: **quantos endereços cada caminho resolveu?**

| `step` | o que é | natureza |
|----|----|----|
| 1 | o código de setor que o CNEFE já traz **é** um código válido de 2022 | tabular |
| 2 | o código do CNEFE é de 2010 e o crosswalk oficial leva a **um único** setor de 2022 | tabular |
| 3 | o código de 2010 virou **vários** setores de 2022; escolhe-se o mais próximo | geométrica |
| 4 | join espacial: o ponto cai **dentro** de um polígono de 2022 | geométrica |
| 5 | o ponto não cai em polígono nenhum; pega-se o setor mais próximo no município | geométrica |

Os dois primeiros confiam no que o CNEFE declara; os três últimos
recuperam o setor a partir da geometria. A proporção entre esses dois
blocos é a medida de quanto o pipeline depende da informação declarada.

## A medição

``` r
todas <- enderecobr::codigos_estados
todas$sigla <- enderecobr::padronizar_estados(todas$codigo_estado, formato = "sigla")
todas$codigo_estado <- as.integer(todas$codigo_estado)

arq <- list.files(DIR_REL, pattern = "[.]parquet$", full.names = TRUE)
todas$disponivel <- todas$codigo_estado %in% as.integer(substr(basename(arq), 1, 2))

# so precisamos de step e do setor final: nada de geometria aqui.
#  - step            = qual tentativa resolveu o endereco
#  - code_sector NA  = a atribuicao foi rejeitada depois, por estar a mais de 1 km
ler_uf <- function(caminho) {
  d <- arrow::read_parquet(caminho, col_select = c("step", "code_sector"))
  data.table::setDT(d)
  d[, .(n = .N, sem_setor_final = sum(is.na(code_sector))), by = step][
    , uf := sub("^\\d+_", "", tools::file_path_sans_ext(basename(caminho)))][]
}

passos <- rbindlist(lapply(arq, ler_uf))
cob    <- as.data.table(todas)[, .(codigo_estado, sigla, disponivel)]
```

> **Cobertura: 27 de 27 UFs — nacional e completa.** Os números abaixo
> valem para o país inteiro.

## Resumo

| caso | natureza | endereços | % do total |
|:---|:---|---:|---:|
| 1 — código de 2022 já no CNEFE | tabular | 97.948.430 | 92.06% |
| 2 — código de 2010, crosswalk 1:1 | tabular | 524.655 | 0.49% |
| 3 — código de 2010, crosswalk 1:N, mais próximo | geométrica | 4.228.504 | 3.97% |
| 4 — join espacial (dentro do polígono) | geométrica | 3.695.205 | 3.47% |
| 5 — mais próximo no município | geométrica | 105 | 0.00% |

De **106.396.899** endereços, **92.55%** foram resolvidos pelos dois
caminhos tabulares (casos 1 e 2) e **7.45%** exigiram recuperação
geométrica (casos 3 a 5).

**O caso 1 domina**: 92.06% dos endereços já trazem no CNEFE um código
de setor válido de 2022. Isso é o que torna o pipeline viável — a
alternativa seria um teste ponto-em-polígono para todos os 106.396.899
endereços.

O caso 2 é pequeno, o que indica que **códigos de 2010 sobrevivendo no
CNEFE são raros**. O peso da recuperação geométrica está nos casos 3 e 4
(7.923.709 endereços juntos).

O caso 5 é residual: **105 endereços** em todo o país não caíram em
nenhum polígono e precisaram do setor mais próximo do município. É o
caminho menos confiável — atribui por proximidade, não por contenção — e
felizmente quase não é usado.

## Nem toda atribuição sobrevive

Depois de atribuir o setor, `identificar_setores()` compara o ponto com
o polígono e **descarta a atribuição** quando o ponto está a mais de 1
km dele: `code_sector` vira `NA` e o código descartado fica guardado em
`code_sector_rejeitado`. O caso que resolveu o endereço não diz,
portanto, que a atribuição foi mantida.

| step |  endereços | rejeitados | % rejeitado |
|-----:|-----------:|-----------:|------------:|
|    1 | 97.948.430 |      6.104 |       0.01% |
|    2 |    524.655 |        164 |       0.03% |
|    3 |  4.228.504 |        529 |       0.01% |
|    4 |  3.695.205 |          0 |       0.00% |
|    5 |        105 |          0 |       0.00% |

No total, **6.797** endereços (0.01%) terminam sem setor. A distribuição
por caso importa: uma taxa alta de rejeição num caso indica que aquele
caminho estava produzindo atribuições ruins, não apenas poucas.

## Por UF

| UF  |      total |      caso1 |   caso2 |   caso3 |   caso4 | caso5 | % geométrica |
|:----|-----------:|-----------:|--------:|--------:|--------:|------:|-------------:|
| PA  |  3.648.688 |  2.841.631 |  11.003 | 488.038 | 308.015 |     1 |       21.82% |
| RO  |    459.607 |    363.918 |   1.403 |  60.609 |  33.677 |     0 |       20.51% |
| SE  |  1.178.377 |    910.959 |  33.023 | 106.903 | 127.492 |     0 |       19.89% |
| AP  |    299.812 |    239.430 |   4.263 |  20.606 |  35.476 |    37 |       18.72% |
| MS  |  1.425.967 |  1.196.141 |   3.956 | 169.931 |  55.939 |     0 |       15.84% |
| PE  |  4.897.781 |  4.189.788 |  11.697 | 406.184 | 290.110 |     2 |       14.22% |
| SC  |  4.030.336 |  3.474.010 |  22.400 | 329.753 | 204.172 |     1 |       13.25% |
| AC  |    373.843 |    326.555 |     195 |  19.116 |  27.977 |     0 |       12.60% |
| MA  |  3.086.449 |  2.713.205 |       0 | 202.384 | 170.859 |     1 |       12.09% |
| AL  |  1.561.633 |  1.370.893 |   6.810 |  94.050 |  89.879 |     1 |       11.78% |
| PI  |  1.705.548 |  1.529.690 |  11.912 |  94.601 |  69.345 |     0 |        9.61% |
| CE  |  4.537.155 |  4.078.831 |  23.584 | 262.908 | 171.827 |     5 |        9.58% |
| PB  |  2.114.727 |  1.944.175 |  11.214 |  89.280 |  70.056 |     2 |        7.53% |
| RR  |    249.268 |    230.830 |     269 |   8.790 |   9.379 |     0 |        7.29% |
| PR  |  5.874.384 |  5.436.388 |  29.449 | 251.273 | 157.270 |     4 |        6.95% |
| DF  |  1.307.955 |  1.223.660 |     238 |  27.438 |  56.619 |     0 |        6.43% |
| SP  | 22.647.398 | 21.092.473 | 167.582 | 468.546 | 918.779 |    18 |        6.13% |
| BA  |  8.528.506 |  7.962.017 |  67.958 | 273.520 | 225.010 |     1 |        5.85% |
| AM  |  1.567.683 |  1.476.644 |   1.163 |  39.119 |  50.733 |    24 |        5.73% |
| MG  | 11.510.900 | 10.812.884 |  49.801 | 355.905 | 292.308 |     2 |        5.63% |
| ES  |  2.146.959 |  2.035.067 |   6.085 |  61.551 |  44.256 |     0 |        4.93% |
| TO  |    784.980 |    744.291 |   4.462 |  19.716 |  16.511 |     0 |        4.62% |
| RS  |  6.145.488 |  5.938.313 |  12.888 | 136.353 |  57.934 |     0 |        3.16% |
| MT  |  1.863.832 |  1.804.313 |   2.474 |  26.120 |  30.925 |     0 |        3.06% |
| RJ  |  8.887.214 |  8.585.292 |  35.390 | 141.756 | 124.770 |     6 |        3.00% |
| GO  |  3.785.317 |  3.685.620 |   5.436 |  55.958 |  38.303 |     0 |        2.49% |
| RN  |  1.777.092 |  1.741.412 |       0 |  18.096 |  17.584 |     0 |        2.01% |

A dependência de recuperação geométrica varia bastante: de 2.01% em RN a
21.82% em PA. Onde essa fração é alta, o código de setor declarado no
CNEFE está menos utilizável.

## Distribuição

![](como-o-setor-foi-atribuido_files/figure-commonmark/fig-1.png)

## Como reproduzir

``` bash
quarto render quality_reports/issues/2026-09-11_como-o-setor-foi-atribuido/como-o-setor-foi-atribuido.qmd
```

Lê **apenas** `data/relacao_endereco_setor/`, que vem do target
`identificacao_setor`. Não acessa a rede do IPEA, não roda o pipeline e
não precisa de geometria — é o mais barato dos dois relatórios.

O chunk `medicao` é cacheado. Se o pipeline for reexecutado, apague
`como-o-setor-foi-atribuido_cache/` para forçar recálculo — o `knitr`
invalida o cache quando o *código* muda, não quando os *dados* mudam.

## Limitações

- Cobertura de 27 de 27 UFs (ver aviso no topo).
- `step` registra qual tentativa **resolveu** o endereço, não se a
  atribuição era correta. Para a qualidade da atribuição, ver o
  relatório companheiro `pontos-fora-do-setor`.
- Endereços sem coordenada não chegam a este estágio e portanto não
  aparecem aqui.
- `versao_dados` = v0.5.0.

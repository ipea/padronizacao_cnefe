# Pontos fora do setor quando a chave é o código preliminar de 2022 (issues \#23 e \#28)


Companheiro do relatório do issue \#23
([`pontos-fora-do-setor`](../2026-09-10_pontos-fora-do-setor/pontos-fora-do-setor.md)),
que mediu quantos pontos do CNEFE caem fora do setor que o pipeline lhes
atribui. Aqui a **mesma medição** é refeita com o setor atribuído pela
lógica proposta no issue \#28: os códigos de setor do CNEFE que não
existem na malha publicada de 2022 são tratados como códigos
**preliminares de 2022**, não como códigos de 2010.

## O que muda na atribuição

A tabela do IBGE `Historico_formacao_Setores_Censitarios_2010_2022.xlsx`
liga cada setor publicado de 2022 ao seu código preliminar. A atribuição
medida aqui é:

| step | regra | origem do setor |
|---:|:---|:---|
| 1 | o código declarado **é** um setor publicado de 2022 → mantém | original |
| 2 | o código declarado é preliminar com **um** sucessor publicado → esse sucessor, **sem** teste geométrico | original |
| 3 | preliminar com **vários** sucessores → o sucessor que **contém** o ponto; se nenhum contém, o **mais próximo** | corrigido |
| 4 | código em nenhuma das colunas → `within` na UF inteira | corrigido |
| 5 | ainda sem setor → mais próximo no município | corrigido |

Os steps 1, 4 e 5 são os de hoje. Os steps 2 e 3 trocam o crosswalk de
2010 pelo preliminar. O step 3 é reportado em dois modos — **contido**
(0 % fora por construção) e **mais_proximo** (100 % fora por construção)
— porque é no segundo que a proposta diverge da atribuição atual.

A medição reaproveita `ajustar_pontos_fora_do_setor()` com o teto
desligado, contra a coordenada original, exatamente como no issue \#23.
Os números dos dois documentos são comparáveis um a um.

> **Cobertura: 27 de 27 UFs — nacional e completa.** Os números abaixo
> valem para o país inteiro.

## Resumo

De **106.814.877** endereços medidos, **9.443.702** (8.84%) caem fora do
polígono do setor atribuído pela chave preliminar. No issue \#23, com a
chave de 2010, eram **9.221.535 (8.67 %)** de 106.396.899.

| Métrica              | Valor       |
|:---------------------|:------------|
| Endereços medidos    | 106.814.877 |
| Fora do setor        | 9.443.702   |
| % fora               | 8.84%       |
| Mediana da distância | 3.5 m       |
| p90 da distância     | 20.0 m      |
| p99 da distância     | 251.2 m     |
| Acima de 1 km        | 8.613       |

## Resultados por tentativa (`step`)

| step | modo         | origem do setor | endereços  | fora      | % fora  |
|-----:|:-------------|:----------------|:-----------|:----------|:--------|
|    1 |              | original        | 98.288.008 | 8.980.410 | 9.14%   |
|    2 |              | original        | 1.374.088  | 90.673    | 6.60%   |
|    3 | contido      | corrigido       | 6.780.162  | 0         | 0.00%   |
|    3 | mais_proximo | corrigido       | 372.619    | 372.619   | 100.00% |

Dois números importam para a decisão de desenho:

- **Step 2 (sucessor único, confiado sem teste geométrico):** 1.374.088
  endereços, dos quais 90.673 (6.60%) estão fora do sucessor. No issue
  \#23 o step 2 (crosswalk de 2010, 1 para 1) tinha 524.655 endereços e
  6,54 % fora. Hoje esses pontos são resolvidos pelo step 4 (`within`),
  que por definição os coloca no setor que os contém.
- **Step 3 por proximidade:** 372.619 endereços cujo código preliminar
  tem vários sucessores e **nenhum deles contém o ponto**. A proposta do
  issue \#28 os atribui ao sucessor mais próximo; a atribuição atual os
  resolve pelo step 4, no setor que de fato os contém.

Controles estruturais: step 3 *contido* dá 0.00% fora (6.780.162
endereços); step 4 dá — (0 endereços — códigos em nenhuma coluna da
tabela do IBGE); step 5 0 endereços.

## Resultados por `nv_geo_coord`

| nv_geo_coord | endereços  | fora      | % fora |
|-------------:|:-----------|:----------|:-------|
|            1 | 99.267.930 | 8.461.440 | 8.52%  |
|            2 | 6.035.883  | 806.864   | 13.37% |
|            3 | 739.318    | 159.470   | 21.57% |
|            4 | 330.347    | 3.180     | 0.96%  |
|            5 | 9.048      | 1.692     | 18.70% |
|            6 | 14.373     | 308       | 2.14%  |
|           NA | 417.978    | 10.748    | 2.57%  |

| nv_geo_coord | % fora (setor original) | % fora (setor corrigido) |
|-------------:|:------------------------|:-------------------------|
|           NA | 2.60%                   | 2.44%                    |
|            1 | 8.77%                   | 5.16%                    |
|            2 | 13.54%                  | 7.24%                    |
|            3 | 21.84%                  | 12.34%                   |
|            4 | 0.70%                   | 8.16%                    |
|            5 | 19.22%                  | 15.98%                   |
|            6 | 2.40%                   | 0.06%                    |

O padrão do issue \#23 se mantém: a taxa de “fora” é maior quando o
setor vem do código declarado pelo CNEFE do que quando o pipeline o
recupera pela geometria. A coluna “corrigido” sobe em relação ao issue
\#23 porque o step 3 por proximidade conta como fora por construção — no
pipeline atual esses pontos vão ao step 4 e ficam dentro. A linha `NA`
são os endereços de RO que existem no CNEFE de hoje mas não em
`padronizacao` (ver Limitações).

## O que muda em relação à atribuição atual

Comparando, endereço a endereço, o setor atribuído hoje (antes da
política de rejeição a 1 km) com o setor atribuído pela chave
preliminar, em 106.396.899 endereços presentes nos dois:

- **212.391** (0.20%) mudam de setor.
- Desses, **211.419** estão **dentro do setor atual** e fora do novo — o
  setor atual é o geometricamente correto e a chave preliminar o troca
  por um vizinho.
- **0** estão dentro do setor novo (e portanto fora do atual) — casos em
  que a chave preliminar corrige a atribuição atual.
- **972** estão fora de ambos.

| step (chave preliminar) | modo         | endereços que mudam de setor |
|------------------------:|:-------------|:-----------------------------|
|                       2 |              | 52.550                       |
|                       3 | mais_proximo | 159.841                      |

| step_atual |        1 |      2 |       3 |
|-----------:|---------:|-------:|--------:|
|          1 | 97948430 |      0 |       0 |
|          2 |        0 | 524655 |       0 |
|          3 |        0 | 128573 | 4099931 |
|          4 |        0 | 718545 | 2976660 |
|          5 |        0 |     31 |      74 |

Matriz de transição: step atual (linhas) × step com a chave preliminar
(colunas)

## Resultados por UF

| UF  | endereços  | fora      | acima de 1 km | % fora | mudam de setor | % mudam |
|:----|:-----------|:----------|:--------------|:-------|:---------------|:--------|
| RJ  | 8.887.214  | 1.339.130 | 196           | 15.07% | 12.274         | 0.14%   |
| SP  | 22.647.398 | 3.151.735 | 123           | 13.92% | 75.076         | 0.33%   |
| ES  | 2.146.959  | 250.336   | 11            | 11.66% | 2.602          | 0.12%   |
| MG  | 11.510.900 | 1.144.057 | 747           | 9.94%  | 18.532         | 0.16%   |
| AM  | 1.567.683  | 145.815   | 208           | 9.30%  | 1.991          | 0.13%   |
| BA  | 8.528.506  | 691.423   | 1.440         | 8.11%  | 10.673         | 0.13%   |
| CE  | 4.537.155  | 353.425   | 24            | 7.79%  | 6.302          | 0.14%   |
| PE  | 4.897.781  | 380.813   | 457           | 7.78%  | 19.338         | 0.39%   |
| AL  | 1.561.633  | 119.904   | 52            | 7.68%  | 5.511          | 0.35%   |
| SE  | 1.178.377  | 79.081    | 2             | 6.71%  | 9.173          | 0.78%   |
| PA  | 3.648.688  | 213.859   | 549           | 5.86%  | 12.567         | 0.34%   |
| RS  | 6.145.488  | 356.686   | 213           | 5.80%  | 3.821          | 0.06%   |
| DF  | 1.307.955  | 74.781    | 0             | 5.72%  | 1.175          | 0.09%   |
| SC  | 4.030.336  | 208.084   | 289           | 5.16%  | 7.034          | 0.17%   |
| MA  | 3.086.449  | 154.109   | 545           | 4.99%  | 8.136          | 0.26%   |
| PB  | 2.114.727  | 105.290   | 12            | 4.98%  | 3.048          | 0.14%   |
| PR  | 5.874.384  | 255.811   | 884           | 4.35%  | 5.167          | 0.09%   |
| RN  | 1.777.092  | 75.811    | 84            | 4.27%  | 380            | 0.02%   |
| GO  | 3.785.317  | 159.817   | 835           | 4.22%  | 1.134          | 0.03%   |
| AC  | 373.843    | 12.148    | 72            | 3.25%  | 965            | 0.26%   |
| RR  | 249.268    | 7.704     | 959           | 3.09%  | 422            | 0.17%   |
| AP  | 299.812    | 8.894     | 66            | 2.97%  | 1.155          | 0.39%   |
| PI  | 1.705.548  | 46.409    | 127           | 2.72%  | 1.511          | 0.09%   |
| RO  | 877.585    | 22.528    | 272           | 2.57%  | 1.478          | 0.17%   |
| MT  | 1.863.832  | 42.209    | 198           | 2.26%  | 1.130          | 0.06%   |
| TO  | 784.980    | 15.979    | 53            | 2.04%  | 845            | 0.11%   |
| MS  | 1.425.967  | 27.864    | 195           | 1.95%  | 951            | 0.07%   |

## Distribuição da distância

<div id="fig-dist">

![](pontos-fora-do-setor-preliminar_files/figure-commonmark/fig-dist-1.png)

Figure 1: Distância do ponto ao setor atribuído, pontos fora do setor,
por origem do setor (escala log).

</div>

## Como reproduzir

``` sh
cd quality_reports/issues/2026-12-02_setores-preliminares-2022
bash rodar_todas.sh 4        # 27 UFs, 4 em paralelo; grava resultados/*.parquet
quarto render pontos-fora-do-setor-preliminar.qmd
```

`medir_uf_preliminar.R` lê o CNEFE pelo `{ipeadatalake}` (rede do IPEA),
os parquets já em `data/` e `crosswalk_setores_2010_2022.parquet`
(derivado do xlsx do IBGE por `02_build_crosswalk.R`). Não roda o
pipeline nem escreve em `data/`.

## Limitações

- A comparação com a atribuição atual usa só os endereços presentes nos
  dois lados (106.396.899 de 106.814.877). Em RO o CNEFE lido hoje do
  datalake tem mais endereços do que o parquet de relacao_endereco_setor
  (RO: 877.585 vs 459.607; os endereços a mais também não existem em
  padronizacao): o CNEFE mudou de versão desde a última execução do
  pipeline — consistente com o arquivo de RO re-divulgado pelo IBGE em
  junho de 2024. Achado lateral, fora do escopo.
- Quantis vindos do histograma log-binado, não das distâncias brutas.
- O step 2 é medido **confiado**, como a proposta do issue \#28 o
  descreve. Uma variante com teste de contenção no step 2 teria, por
  construção, 0 % fora nesse step e devolveria ao step 4 exatamente os
  endereços contados como “fora” no step 2 acima.
- `versao_dados` = v0.5.0; malha `census_tracts_2022.parquet` de
  `geobr`.
- Tempo de execução: 20 min de CPU somados (3.1 min na UF mais longa).

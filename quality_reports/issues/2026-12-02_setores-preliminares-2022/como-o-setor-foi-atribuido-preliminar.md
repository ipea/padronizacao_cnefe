# Como o setor censitário seria atribuído com a chave preliminar de 2022 (issues \#16 e \#28)


Mesma pergunta do issue \#16 — *a qual setor censitário cada ponto do
CNEFE pertence?* — e mesma medição (qual tentativa resolveu cada
endereço), mas com os códigos não publicados lidos como **preliminares
de 2022** (issue \#28), não como códigos de 2010. Os passos propostos em
\#28:

| passo | regra | tipo |
|----|----|----|
| 1 | código do CNEFE já é um setor publicado de 2022 | tabular |
| 2 | código preliminar → um único setor publicado | tabular |
| 3a | código preliminar → vários setores; o que **contém** o ponto | geométrico (candidatos) |
| 3b | nenhum candidato contém o ponto → candidato **mais próximo** | geométrico (candidatos) |
| 4 | código em nenhuma coluna → join espacial na UF | geométrico |
| 5 | ponto fora de todo polígono → mais próximo no município | geométrico |

Fonte: CNEFE lido hoje do datalake (106.814.877 endereços, 27 UFs; ver
nota sobre RO) e `crosswalk_setores_2010_2022.parquet` (IBGE, *Histórico
de formação dos setores*). Medição em `medir_uf_preliminar.R`.

## Resumo

| caso |  endereços |      % | \> 1 km (rejeitados) | % rej. |
|:-----|-----------:|-------:|---------------------:|-------:|
| 1    | 98.288.008 | 92.02% |                6.270 |  0.01% |
| 2    |  1.374.088 |  1.29% |                  669 |  0.05% |
| 3a   |  6.780.162 |  6.35% |                    0 |  0.00% |
| 3b   |    372.619 |  0.35% |                1.674 |  0.45% |

Tabular: 99.662.096 (93.30%); geométrico: 7.152.781 (6.70%). **Nenhum
endereço cai nos passos 4–5**: todo código do CNEFE está na tabela do
IBGE, como afirma \#28. A regra de rejeição é a atual (\> 1 km do
polígono atribuído): 8.613 endereços (0.01%), contra 6.797 hoje — a
diferença vem quase toda do passo 3b, que por construção atribui um
setor que não contém o ponto.

## Comparação com a atribuição atual (#16)

| caso | atual (chave 2010, \#16) | proposto (chave preliminar) |
|:-----|-------------------------:|----------------------------:|
| 1    |               97.948.430 |                  98.288.008 |
| 2    |                  524.655 |                   1.374.088 |
| 3    |                4.228.504 |                           — |
| 3a   |                        — |                   6.780.162 |
| 3b   |                        — |                     372.619 |
| 4    |                3.695.205 |                           — |
| 5    |                      105 |                           — |

O passo 1 não muda (mesmos códigos publicados; a diferença de total vem
de RO). Os passos 2–3 da chave preliminar absorvem **todo** o passo 4
atual (3,7 M endereços resolvidos hoje por join espacial na UF inteira
passam a ser resolvidos a partir de poucos candidatos). O custo está no
3b:

dos 370.764 endereços do passo 3b presentes também na saída atual,
158.984 (42.88%) estão **dentro de um setor publicado** que não é
sucessor do código declarado — a atribuição atual (passo 4) encontra
esse setor; o 3b o troca pelo vizinho mais próximo. Os demais 211.780
recebem hoje, em 210.923 casos, o mesmo setor — também por proximidade
(passo 3 atual) — e nos restantes um setor que tampouco contém o ponto:
sem diferença de qualidade.

**Síntese recomendada**: adotar a chave preliminar (passos 1, 2, 3a) e,
no lugar do 3b, cair para os passos 4–5 atuais. Implementada e testada
em AC, RO e SE: o setor final só muda para pontos que hoje os passos 2–3
(crosswalk de 2010 confiado ou mais próximo) deixam fora do setor e que
o `within` passa a colocar no setor que os contém (578, 1.068 e 7.121
endereços); nenhum ponto sai de um setor que o contém. A atribuição fica
mais rápida e corretamente documentada.

## Por UF

| UF  |      total |          1 |       2 |      3a |     3b | % geom. |
|:----|-----------:|-----------:|--------:|--------:|-------:|--------:|
| PA  |  3.648.688 |  2.841.631 |  34.397 | 736.175 | 36.485 |  21.18% |
| RO  |    877.585 |    703.496 |   4.595 | 165.240 |  4.254 |  19.31% |
| AP  |    299.812 |    239.430 |  13.293 |  45.728 |  1.361 |  15.71% |
| MS  |  1.425.967 |  1.196.141 |  10.034 | 216.443 |  3.349 |  15.41% |
| PE  |  4.897.781 |  4.189.788 |  25.882 | 638.320 | 43.791 |  13.93% |
| SC  |  4.030.336 |  3.474.010 |  48.024 | 491.562 | 16.740 |  12.61% |
| SE  |  1.178.377 |    910.959 | 121.341 | 139.214 |  6.863 |  12.40% |
| AC  |    373.843 |    326.555 |   1.129 |  44.677 |  1.482 |  12.35% |
| MA  |  3.086.449 |  2.713.205 |      63 | 355.262 | 17.919 |  12.09% |
| AL  |  1.561.633 |  1.370.893 |  27.954 | 153.435 |  9.351 |  10.42% |
| CE  |  4.537.155 |  4.078.831 |  51.945 | 392.311 | 14.068 |   8.96% |
| PI  |  1.705.548 |  1.529.690 |  38.378 | 134.882 |  2.598 |   8.06% |
| RR  |    249.268 |    230.830 |   1.897 |  16.029 |    512 |   6.64% |
| PB  |  2.114.727 |  1.944.175 |  30.494 | 134.394 |  5.664 |   6.62% |
| PR  |  5.874.384 |  5.436.388 |  57.843 | 368.771 | 11.382 |   6.47% |
| DF  |  1.307.955 |  1.223.660 |   1.710 |  80.570 |  2.015 |   6.31% |
| AM  |  1.567.683 |  1.476.644 |   9.596 |  77.850 |  3.593 |   5.20% |
| BA  |  8.528.506 |  7.962.017 | 139.936 | 410.143 | 16.410 |   5.00% |
| SP  | 22.647.398 | 21.092.473 | 467.252 | 998.752 | 88.921 |   4.80% |
| MG  | 11.510.900 | 10.812.884 | 148.479 | 509.088 | 40.449 |   4.77% |
| ES  |  2.146.959 |  2.035.067 |  16.491 |  89.287 |  6.114 |   4.44% |
| TO  |    784.980 |    744.291 |  13.508 |  26.435 |    746 |   3.46% |
| RS  |  6.145.488 |  5.938.313 |  21.563 | 175.183 | 10.429 |   3.02% |
| MT  |  1.863.832 |  1.804.313 |   6.028 |  52.022 |  1.469 |   2.87% |
| RJ  |  8.887.214 |  8.585.292 |  73.012 | 204.666 | 24.244 |   2.58% |
| GO  |  3.785.317 |  3.685.620 |   9.244 |  88.772 |  1.681 |   2.39% |
| RN  |  1.777.092 |  1.741.412 |       0 |  34.951 |    729 |   2.01% |

A dependência de resolução geométrica vai de 2.01% (RN) a 21.18% (PA) —
a mesma ordenação do issue \#16, porque os mesmos endereços migram de
“passo 4” para “passo 3a”.

## Distribuição

![](como-o-setor-foi-atribuido-preliminar_files/figure-commonmark/fig-1.png)

## Limitações

- RO: o CNEFE lido hoje tem 877.585 endereços contra 459.607 no pipeline
  — arquivo de RO re-divulgado pelo IBGE em junho de 2024. Afeta só o
  total, não a lógica.
- Como em \#16, o passo diz qual tentativa resolveu o endereço, não se o
  setor está certo; a qualidade está em
  [`pontos-fora-do-setor-preliminar.md`](pontos-fora-do-setor-preliminar.md).
- Reproduzir: `bash rodar_todas.sh` (≈ 20 min, rede IPEA) e
  `quarto render como-o-setor-foi-atribuido-preliminar.qmd`.

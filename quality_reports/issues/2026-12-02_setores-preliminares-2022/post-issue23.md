## Atualização: pontos fora do setor com a chave **preliminar de 2022** (#28)

Mesma medição do relatório acima — distância do ponto ao polígono do setor atribuído, pela
`ajustar_pontos_fora_do_setor()` sem teto, contra a coordenada original — mas com os códigos
não publicados lidos como preliminares de 2022 (passos de #28: sucessor único → confiado;
vários sucessores → o que contém o ponto, senão o mais próximo). 27 UFs, CNEFE lido hoje do
datalake.

| | chave 2010 (acima) | chave preliminar |
|---|---:|---:|
| Endereços | 106.396.899 | 106.814.877 |
| Fora do setor | 9.221.535 (8,67 %) | 9.443.702 (8,84 %) |
| Mediana / p90 / p99 da distância | 3,5 / 20,0 / 223,9 m | 3,5 / 20,0 / 251,2 m |
| Acima de 1 km (rejeitados) | 6.797 | 8.613 |

Por passo (chave preliminar):

| passo | regra | endereços | % fora |
|---|---|---:|---:|
| 1 | código publicado, mantido | 98.288.008 | 9,14 % |
| 2 | preliminar → sucessor único, confiado | 1.374.088 | 6,60 % |
| 3a | preliminar → sucessor que contém o ponto | 6.780.162 | 0 % |
| 3b | nenhum sucessor contém → mais próximo | 372.619 | 100 % |
| 4–5 | código em nenhuma coluna | 0 | — |

**O problema não muda.** 98 % dos pontos fora do setor vêm do passo 1 — o código publicado que o
próprio CNEFE declara, idêntico nas duas chaves — e o passo 2 tem a mesma taxa de "fora" de hoje
(6,60 % vs 6,54 %). A inconsistência é entre código e coordenada no CNEFE, não na tradução de
códigos.

**Endereço a endereço** (106,4 M presentes nos dois lados): 212.391 (0,20 %) mudariam de setor;
em 211.419 o ponto está *dentro* do setor atual e fora do novo; em **0** casos a chave
preliminar corrige a atribuição atual. As mudanças vêm do passo 2 confiado (52.550) e do 3b
(159.841), onde hoje o `within` na UF encontra o setor que contém o ponto.

![distância ao setor, por origem](pontos-fora-do-setor-preliminar_files/figure-commonmark/fig-dist-1.png)

Conclusão: adotar a chave preliminar (está correta e esvazia os passos 4–5), mas manter o teste
de contenção — sem o "mais próximo entre os sucessores". Isso ainda corrige os pontos que hoje os passos 2–3
colocam fora do setor (AC 578, RO 1.068, SE 7.121 — 0,15–0,60 %), sem tirar nenhum ponto de um setor
que o contém;
a questão deste issue (código × coordenada) segue aberta e independente da chave.

Relatório completo e scripts: `quality_reports/issues/2026-12-02_setores-preliminares-2022/`
(`pontos-fora-do-setor-preliminar.md`). Nota: RO tem 877.585 endereços no CNEFE lido hoje vs
459.607 no pipeline — arquivo de RO re-divulgado pelo IBGE em junho de 2024.

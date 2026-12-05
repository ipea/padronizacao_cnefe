Obrigado pela sugestão — o diagnóstico está correto e confirmamos nacionalmente. Refizemos as
análises de #16 (como o setor é atribuído) e #23 (pontos fora do setor) com a chave
`GEOCODIGO_2022_PRELIMINAR`, nas 27 UFs (106,8 M endereços, CNEFE lido do datalake do IPEA).

**1. A chave.** Todo código do CNEFE ausente da malha publicada está na coluna preliminar da
tabela do IBGE; nenhum fica sem correspondência. Os códigos de 2010 que usávamos são um
subconjunto dela — por isso o crosswalk funcionava, com o resto caindo no join espacial. Os
passos propostos, nos nossos dados (vs. os seus 1,25 M / 6,24 M / 320 mil):

| passo | regra | endereços | % fora do setor |
|---|---|---:|---:|
| 1 | preliminar → 1 setor publicado, confiado | 1.374.088 | 6,60 % |
| 2 | preliminar → N, o que contém o ponto | 6.780.162 | 0 % |
| 3 | nenhum contém → mais próximo | 372.619 (4,4 %) | 100 % |

Os 3,7 M de endereços que hoje só resolvemos por join espacial na UF inteira (#16, caso 4) passam
a ser resolvidos a partir de poucos candidatos. Ganho real de velocidade e de documentação.

**2. O fallback.** Endereço a endereço, a proposta mudaria o setor de 212.391 pontos (0,20 %).
Em 211.419 deles o ponto está **dentro do setor atual** e fora do novo; em **0** casos a chave
preliminar corrige a atribuição atual. As mudanças vêm do passo 1 confiado (52.550) e do passo 3
(159.841): em 43 % dos pontos do passo 3 existe um setor publicado — não sucessor do código
declarado — que contém o ponto, e o `within` na UF o encontra. "Mais próximo entre os
sucessores" é exatamente onde a proposta perde.

**3. Pontos fora do setor (#23).** Não muda: 8,84 % fora com a chave preliminar vs 8,67 % hoje
(mediana 3,5 m, p99 251 m; 8.613 acima de 1 km vs 6.797). 98 % desses pontos vêm de códigos
**publicados** declarados pelo próprio CNEFE, idênticos nas duas chaves — a inconsistência é
código × coordenada, não tradução de códigos.

**O que vamos fazer:** adotar a chave preliminar nos passos 1–2 da sua proposta, exigir contenção
também no passo 1 (sucessor único) e, no lugar do passo 3, manter o fallback atual (`within` na
UF, depois mais próximo no município). Implementado e testado em AC, RO e SE: o setor final só muda
para pontos que hoje estão **fora** do setor atribuído pelos passos 2–3 (crosswalk de 2010 confiado ou
mais próximo) e que o `within` passa a colocar no setor que os contém — 578, 1.068 e 7.121 endereços
(0,15 %, 0,23 % e 0,60 %); nenhum ponto sai de um setor que o contém. Pipeline mais rápido e
corretamente descrito. A tabela do IBGE entra como target (`historico_setores`) com o crosswalk
em `data_raw/`.

Detalhes e scripts: `quality_reports/issues/2026-12-02_setores-preliminares-2022/`
(`como-o-setor-foi-atribuido-preliminar.md`, `pontos-fora-do-setor-preliminar.md`); resumos em
#16 e #23.

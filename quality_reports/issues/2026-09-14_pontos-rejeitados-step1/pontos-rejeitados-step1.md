# Os 6.104 pontos do step 1 rejeitados pelo teto de 1 km: há padrão?


> **Cobertura: 27 de 27 UFs — nacional e completa.** `versao_dados` =
> v0.5.0.

Companheiro de
[`pontos-fora-do-setor`](../2026-09-10_pontos-fora-do-setor/pontos-fora-do-setor.md)
(quanto os pontos saem do seu setor) e de
[`como-o-setor-foi-atribuido`](../2026-09-11_como-o-setor-foi-atribuido/como-o-setor-foi-atribuido.md)
(qual tentativa resolveu cada endereço). Aqui olhamos **só para os
rejeitados do step 1** e perguntamos: eles têm padrão, ou são ruído
espalhado?

## A pergunta

`identificar_setores()` resolve 97.948.430 endereços pelo **step 1** — o
código de setor que o próprio CNEFE já traz é um código válido de 2022,
aceito sem verificação geométrica. No último passo,
`ajustar_pontos_fora_do_setor()` confere o ponto contra o polígono e,
quando a distância passa de 1 km, **descarta a atribuição**:
`code_sector` vira `NA` e o código descartado fica em
`code_sector_rejeitado`.

**6.104 endereços do step 1 caem nessa faixa.** São 0.0062% do step 1 —
uma fração minúscula, mas não é ruído: quase tudo nela tem estrutura.

## Resumo dos achados

| \# | Achado | Número |
|----|----|----|
| 1 | Todos caem **dentro** de algum setor de 2022 — nenhum está fora da malha | 6.104 / 6.104 |
| 2 | O setor **declarado** é sempre do mesmo município do endereço | 6.104 / 6.104 |
| 3 | O setor que **contém** o ponto está no mesmo **subdistrito** do declarado | 5.945 (97.40%) |
| 4 | A coordenada é do nível **mais preciso** (`nv_geo_coord == 1`) | 5.835 (95.59%) |
| 5 | Concentração: 10 municípios respondem por | 25.28% |
| 6 | Setores em que **100 %** dos endereços foram rejeitados | 31 de 587 |
| 7 | RR, fora da curva: taxa por 100 mil endereços do step 1 | 415.46 vs. 6.2 nacional |

**A leitura de uma frase:** não é coordenada ruim, é **código de setor
errado** — e errado de um jeito específico, *dentro do mesmo
subdistrito*, concentrado num punhado de municípios rurais.

## 1. O problema não é a coordenada

Se os pontos fossem coordenadas corrompidas, cairiam no mar, no país
errado, ou fora da malha. Nenhum cai.

| o setor que contém o ponto está em…           | endereços |      % |
|:----------------------------------------------|----------:|-------:|
| mesmo município, distrito e subdistrito       |     5.945 | 97.40% |
| mesmo município, outro distrito               |       106 |  1.74% |
| outro município                               |        45 |  0.74% |
| mesmo município e distrito, outro subdistrito |         8 |  0.13% |

O código IBGE de 15 dígitos é
`UF(2) | município(5) | distrito(2) | subdistrito(2) | setor(4)`. Em
**97.40%** dos casos, o código declarado e o código do setor que de fato
contém o ponto **só diferem nos 4 últimos dígitos** — o número
sequencial do setor. O erro nunca sobe a hierarquia: o município está
sempre certo.

E a coordenada é boa. A coluna **lift** compara a composição dos
rejeitados com a do CNEFE nacional inteiro (106.396.899 endereços): lift
1 = o nível aparece entre os rejeitados na mesma proporção em que
aparece no CNEFE.

| nv_geo_coord | % no CNEFE | rejeitados | % dos rejeitados |  lift | mediana dist. (m) |
|-------------:|-----------:|-----------:|-----------------:|------:|------------------:|
|            1 |   93.2996% |      5.835 |           95.59% |   1.0 |             1.576 |
|            2 |    5.6730% |          0 |            0.00% |     — |                 — |
|            3 |    0.6949% |         23 |            0.38% |   0.5 |             5.568 |
|            4 |    0.3105% |         11 |            0.18% |   0.6 |             1.499 |
|            5 |    0.0085% |         21 |            0.34% |  40.5 |             2.574 |
|            6 |    0.0135% |        214 |            3.51% | 259.5 |             1.778 |

95.6% dos rejeitados estão no nível de precisão **1**, o mais fino do
CNEFE — e o nível 1 não está sub-representado (lift 1.0). Não há para
onde empurrar a culpa: uma coordenada de nível 1 a 1,6 km do setor que
ela mesma declara é uma contradição interna do registro.

Mas as caudas contam algo:

- **Os dois níveis grosseiros são os mais sobre-representados.** Nível 5
  (localidade) tem lift 40× e nível 6 (setor censitário) lift 260×.
  Juntos são 235 dos 6.104 rejeitados — 0.022% do CNEFE virando 3.8% das
  rejeições. São exatamente os dois níveis que `agregar_cnefe()` já
  trata como suspeitos (`R/agregacao.R:67`, INV-9: níveis 5-6 só entram
  quando o setor tem ≤ 0,1 km²), o que é uma confirmação independente
  daquele corte. Dos rejeitados de nível 6, 94 % estão em RR.
- **Nível 2 não aparece nenhuma vez.** São 6.035.883 endereços (5.7% do
  CNEFE) e **zero** rejeições. Não temos nos dados de `data/` o que
  explique isso; fica registrado como fato a investigar contra a
  documentação do CNEFE sobre o que o nível 2 significa.

Mesmo assim, o volume está no nível 1: em números absolutos o problema é
de **código de setor**, não de precisão de coordenada. A precisão
explica quem está na cauda, não a cauda inteira.

> [!NOTE]
>
> Uma hipótese que **não** se sustentou: `nv_geo_coord == 6` significa
> coordenada = centróide de setor, e esperava-se que esses 214 pontos
> fossem o centróide de um setor vizinho. Medido: só 6 dos 214 estão a
> menos de 100 m do centróide do setor que os contém, e nenhum do
> centróide do setor declarado. O nível 6 está sobre-representado, mas o
> mecanismo não é “centróide do setor errado”.

## 2. Onde está

| UF  |     step 1 | rejeitados | por 100 mil | mediana dist. (m) |
|:----|-----------:|-----------:|------------:|------------------:|
| RR  |    230.830 |        959 |      415.46 |             2.060 |
| RO  |    363.918 |         83 |       22.81 |             1.598 |
| AC  |    326.555 |         59 |       18.07 |             1.396 |
| GO  |  3.685.620 |        660 |       17.91 |             1.831 |
| BA  |  7.962.017 |      1.037 |       13.02 |             1.483 |
| PA  |  2.841.631 |        360 |       12.67 |             3.154 |
| PR  |  5.436.388 |        611 |       11.24 |             1.779 |
| AM  |  1.476.644 |        165 |       11.17 |             1.257 |
| MA  |  2.713.205 |        246 |        9.07 |             1.346 |
| MT  |  1.804.313 |        161 |        8.92 |             1.366 |
| PI  |  1.529.690 |        108 |        7.06 |             1.798 |
| AP  |    239.430 |         16 |        6.68 |             3.332 |
| TO  |    744.291 |         46 |        6.18 |             1.293 |
| SC  |  3.474.010 |        199 |        5.73 |             1.375 |
| MG  | 10.812.884 |        599 |        5.54 |             1.597 |
| RN  |  1.741.412 |         84 |        4.82 |             1.512 |
| PE  |  4.189.788 |        191 |        4.56 |             1.259 |
| MS  |  1.196.141 |         45 |        3.76 |             1.366 |
| AL  |  1.370.893 |         49 |        3.57 |             1.258 |
| RS  |  5.938.313 |        185 |        3.12 |             1.360 |
| RJ  |  8.585.292 |        189 |        2.20 |             1.174 |
| ES  |  2.035.067 |         11 |        0.54 |             1.049 |
| CE  |  4.078.831 |         15 |        0.37 |             1.366 |
| PB  |  1.944.175 |          6 |        0.31 |             1.946 |
| SE  |    910.959 |          2 |        0.22 |             1.108 |
| SP  | 21.092.473 |         18 |        0.09 |             1.274 |
| DF  |  1.223.660 |          0 |        0.00 |                 — |

**RR é um caso à parte:** 415.46 rejeições por 100 mil endereços do step
1, contra 6.2 nacional — cerca de **67×**. Com 0.24% do step 1 nacional,
RR carrega 15.71% das rejeições. No outro extremo, SP tem 18 rejeições
em 21.092.473 endereços — o código de setor do CNEFE em SP é
essencialmente confiável.

<div id="fig-uf">

<img src="pontos-rejeitados-step1_files/figure-commonmark/fig-uf-1.png"
id="fig-uf" />

Figure 1

</div>

### Concentração municipal

| UF  | município                   | endereços | mediana dist. (m) |
|:----|:----------------------------|----------:|------------------:|
| RR  | BOA VISTA                   |       281 |             1.963 |
| RR  | ALTO ALEGRE                 |       203 |             1.757 |
| PA  | BREU BRANCO                 |       181 |             5.214 |
| RR  | AMAJARI                     |       170 |             5.235 |
| GO  | SENADOR CANEDO              |       136 |             2.138 |
| RR  | UIRAMUTA                    |       134 |             1.824 |
| PR  | JAGUARIAIVA                 |       132 |             3.192 |
| GO  | SANTO ANTONIO DO DESCOBERTO |       106 |             2.196 |
| BA  | GUARATINGA                  |       105 |             5.350 |
| GO  | TRINDADE                    |        95 |             1.586 |
| MG  | JEQUITAI                    |        88 |             2.567 |
| BA  | TAPEROA                     |        84 |             1.222 |
| MG  | MARTINHO CAMPOS             |        83 |             1.788 |
| RN  | TIBAU DO SUL                |        82 |             1.508 |
| MG  | PIRAPORA                    |        80 |             1.552 |

São 369 municípios no total, de 5.570 — os 10 maiores respondem por
25.28% e os 50 maiores por 61.60%. O problema é **localizado**, não
difuso.

## 3. É o setor inteiro ou só alguns endereços?

587 setores distintos aparecem como “declarado e rejeitado”. Para cada
um, a fração dos seus endereços do step 1 que foi rejeitada:

| % do setor rejeitado | setores |
|:---------------------|--------:|
| ≤1 %                 |     134 |
| 1-5 %                |     184 |
| 5-10 %               |      94 |
| 10-25 %              |      92 |
| 25-50 %              |      40 |
| 50-75 %              |      10 |
| 75-99 %              |       2 |
| 100 %                |      31 |

Mediana: **4.3 %**. Ou seja, no caso típico só uma minoria dos endereços
do setor está longe demais — o setor existe, a maior parte dos seus
endereços está no lugar, e um punhado escapou. Mas há **31 setores em
que 100 % dos endereços foram rejeitados** — esses são setores cujo
código o CNEFE aplica a um conjunto de endereços que está inteiro noutro
lugar:

| UF  | município   | setor           | endereços |
|:----|:------------|:----------------|----------:|
| RR  | AMAJARI     | 140002705000051 |        50 |
| RR  | ALTO ALEGRE | 140005005000147 |        44 |
| RR  | AMAJARI     | 140002705000052 |        41 |
| RR  | ALTO ALEGRE | 140005005000152 |        29 |
| PA  | ALTAMIRA    | 150060207000051 |        22 |
| RR  | ALTO ALEGRE | 140005005000106 |        20 |
| RR  | ALTO ALEGRE | 140005005000116 |        16 |
| RR  | ALTO ALEGRE | 140005005000089 |        13 |
| RR  | AMAJARI     | 140002705000097 |        11 |
| AM  | PAUINI      | 130350205000090 |        10 |

Os maiores em volume absoluto:

| UF | município | setor | endereços no setor | rejeitados | % |
|:---|:---|:---|---:|---:|---:|
| PA | BREU BRANCO | 150178205000085 | 169 | 166 | 98.2 |
| GO | SENADOR CANEDO | 522045405000151 | 659 | 118 | 17.9 |
| BA | GUARATINGA | 291180805000024 | 225 | 105 | 46.7 |
| GO | TRINDADE | 522140305000240 | 145 | 95 | 65.5 |
| BA | TAPEROA | 293120205000006 | 434 | 84 | 19.4 |
| GO | SANTO ANTONIO DO DESCOBERTO | 521975305000124 | 237 | 84 | 35.4 |
| MG | MARTINHO CAMPOS | 314050605000009 | 122 | 81 | 66.4 |
| MG | PIRAPORA | 315120605000097 | 650 | 80 | 12.3 |
| BA | RUY BARBOSA | 292720015000003 | 241 | 79 | 32.8 |
| MA | ITAPECURU MIRIM | 210540105000127 | 229 | 73 | 31.9 |
| MG | JEQUITAI | 313560505000009 | 311 | 70 | 22.5 |
| BA | BARREIRAS | 290320105000124 | 320 | 66 | 20.6 |

## 4. A assinatura rural

| setor                 | p10 (km²) | mediana (km²) | p90 (km²) |
|:----------------------|----------:|--------------:|----------:|
| declarado (rejeitado) |      0.17 |          1.33 |     60.87 |
| que contem o ponto    |      1.47 |         42.36 |    446.99 |

O setor **declarado** é pequeno (mediana 1.33 km²); o setor que
**contém** o ponto é 32× maior (mediana 42.36 km²). O padrão é o
endereço estar solto num setor rural extenso enquanto o código que ele
carrega é o de um setor pequeno e compacto nas redondezas — compatível
com endereço rural recebendo o código do núcleo urbano próximo, e com a
geografia dos municípios mais afetados (Amajari e Alto Alegre em RR,
Breu Branco e São Félix do Xingu no PA, Guaratinga na BA).

### Os que atravessam a fronteira municipal

| UF | município declarado | município onde caiu | endereços | mediana dist. (m) | vizinhos |
|:---|:---|:---|---:|---:|:--:|
| PA | SAO FELIX DO XINGU | OURILANDIA DO NORTE | 15 | 2.148 | sim |
| SP | SILVEIRAS | CUNHA | 8 | 1.034 | sim |
| MA | SAO PEDRO DA AGUA BRANCA | ABEL FIGUEIREDO | 4 | 1.017 | sim |
| PR | LAPA | SAO JOAO DO TRIUNFO | 3 | 1.003 | sim |
| RN | MESSIAS TARGINO | JANDUIS | 2 | 8.872 | sim |
| AC | BRASILEIA | XAPURI | 1 | 1.350 | sim |
| RR | NORMANDIA | UIRAMUTA | 1 | 3.632 | sim |
| PA | ALMEIRIM | VITORIA DO JARI | 1 | 1.278 | sim |
| AP | AMAPA | PRACUUBA | 1 | 1.708 | sim |
| PE | PESQUEIRA | ARCOVERDE | 1 | 2.251 | sim |
| PE | TUPANATINGA | BUIQUE | 1 | 1.400 | sim |
| AL | SAO BRAS | PORTO REAL DO COLEGIO | 1 | 3.510 | sim |
| MG | LAGOA SANTA | PEDRO LEOPOLDO | 1 | 1.113 | sim |
| MG | NOVORIZONTE | FRUTA DE LEITE | 1 | 5.037 | sim |
| PR | SAO MIGUEL DO IGUACU | ITAIPULANDIA | 1 | 2.481 | sim |
| SC | CURITIBANOS | BRUNOPOLIS | 1 | 1.022 | sim |
| SC | ENTRE RIOS | IPUACU | 1 | 1.020 | sim |
| RS | PASSO FUNDO | MARAU | 1 | 1.024 | sim |

45 endereços em 18 pares de municípios. Os dois municípios de cada par
**se tocam** — testado, não suposto: dissolvendo os setores em polígonos
municipais, `ST_Intersects` dá verdadeiro para 18 dos 18 pares. Com a
distância mediana em torno de 1 km na maioria deles, esses casos são
compatíveis com imprecisão de fronteira, não com código errado — **com
duas exceções**: MESSIAS TARGINO → JANDUÍS (RN) a 8.872 m e NORMANDIA →
UIRAMUTÃ (RR) a 3.632 m estão longe demais para ser borda, mesmo entre
vizinhos.

## 5. Quão arbitrário é o teto de 1 km?

O corte de 1 km não é um penhasco natural. Medindo **todos** os
97.948.430 pontos do step 1 contra o seu setor:

| distância ao setor declarado |  endereços | % do step 1 |
|:-----------------------------|-----------:|------------:|
| 0 (dentro)                   | 88.976.796 |    90.8405% |
| 0-1m                         |  1.834.419 |     1.8728% |
| 1-10m                        |  5.261.530 |     5.3717% |
| 10-50m                       |  1.454.280 |     1.4847% |
| 50-100m                      |    191.359 |     0.1954% |
| 100-250m                     |    148.537 |     0.1516% |
| 250-500m                     |     62.275 |     0.0636% |
| 500-750m                     |      8.813 |     0.0090% |
| 750m-1km                     |      4.317 |     0.0044% |
| 1-1,5km                      |      2.804 |     0.0029% |
| 1,5-2km                      |      1.086 |     0.0011% |
| 2-5km                        |      1.717 |     0.0018% |
| \>5km                        |        497 |     0.0005% |

| teto adotado | endereços rejeitados |
|:-------------|---------------------:|
| 500 m        |               19.234 |
| 750 m        |               10.421 |
| 1 km         |                6.104 |
| 1,5 km       |                3.300 |
| 2 km         |                2.214 |
| 5 km         |                  497 |

<div id="fig-dist">

<img
src="pontos-rejeitados-step1_files/figure-commonmark/fig-dist-1.png"
id="fig-dist" />

Figure 2

</div>

9.16% dos pontos do step 1 caem fora do seu setor, mas a massa está em
**menos de 10 metros** — precisão de borda, não erro. A cauda decai
suavemente e **1 km não marca nenhuma quebra**: baixar o teto para 500 m
rejeitaria 19.234, subir para 2 km rejeitaria 2.214. O número 6.104 é
uma consequência da política, não uma propriedade dos dados.

O que **é** propriedade dos dados: dentro dessa cauda, a estrutura
descrita nas seções 1 a 4 é consistente e não parece com ruído de
medição.

## Como reproduzir

``` bash
cd quality_reports/issues/2026-09-14_pontos-rejeitados-step1
Rscript extrair.R        # ~2 min  — varre as 27 UFs, extrai os rejeitados do step 1
Rscript espacializar.R   # ~30 s   — acha o setor de 2022 que de fato contém cada ponto
Rscript diagnostico.R    # ~90 s   — agrega em _resultados/*.csv
quarto render pontos-rejeitados-step1.qmd
```

Lê **apenas** parquets já gravados em `data/`
(`relacao_endereco_setor/`, `cnefe_padrao_geocodebr/`,
`census_tracts_2022.parquet`). Não acessa a rede do IPEA, não roda o
pipeline e não altera nada.

> [!WARNING]
>
> ### O parquet dos pontos é microdado
>
> `extrair.R` grava `data/diagnostico/pontos_rejeitados_step1.parquet`
> com logradouro, número, CEP e coordenada de 6.104 endereços reais.
> Fica sob `data/`, que é **gitignored**
> (`.claude/rules/confidential-data.md`): não versionar, não publicar
> linha a linha. Só os agregados em `_resultados/` e este documento saem
> daqui.

## O que o parquet contém

Uma linha por endereço rejeitado, 6.104 linhas:

| coluna | conteúdo |
|----|----|
| `uf`, `code_address` | identificação do endereço |
| `step`, `ajustado`, `dist_metros` | saída de `ajustar_pontos_fora_do_setor()` |
| `code_sector_rejeitado`, `..._chr` | o código que o CNEFE declarou e o pipeline descartou |
| `code_muni_setor`, `code_state_setor` | município e UF embutidos naquele código |
| `code_muni`, `municipio`, `localidade`, `cep`, `logradouro`, `numero` | endereço padronizado |
| `nv_geo_coord` | nível de precisão da coordenada no CNEFE |
| `lon`, `lat` | coordenada original, preservada (o ponto não foi deslocado) |
| `code_tract_contem`, `code_muni_contem`, `code_state_contem` | o setor de 2022 que **realmente** contém o ponto |
| `caiu_em_setor`, `contem_mesmo_muni`, `contem_mesma_uf`, `muni_bate`, `uf_bate` | os testes das seções 1 e 2 |
| `area_km2_setor_rejeitado` | área do setor declarado (IBGE 2022) |
| `cnefe_igual_rejeitado` | o código sobreviveu intacto do CNEFE bruto até a rejeição |

## Limitações

- Mede o estado **depois** da correção da malha de 2026-09-10. Não há
  antes/depois.
- `dist_metros` é a distância do ponto à **borda** do polígono
  dissolvido do setor declarado, como em produção — não ao centróide.
- A contenção (`code_tract_contem`) usa `ST_Covers` sobre a malha
  nacional; ponto exatamente sobre a fronteira conta como dentro do
  polígono testado primeiro. Nenhum ponto caiu em dois setores.
- O documento não propõe mudar o teto de 1 km nem a política de rejeição
  — mede e descreve. A decisão de 2026-09-10 está registrada em
  `MEMORY.md`.
- Endereços sem coordenada não chegam a este estágio e não aparecem
  aqui.

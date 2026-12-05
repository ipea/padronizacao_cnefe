# Issue #28 — os códigos de setor do CNEFE são preliminares de 2022, não de 2010

**Pergunta:** trocar a chave do crosswalk de `GEOCODIGO_2010` para `GEOCODIGO_2022_PRELIMINAR`
mudaria o setor atribuído aos endereços? Medido em AC, RO e SE (2026-12-02), comparando o
`code_sector` final de `relacao_endereco_setor` com o setor que a lógica proposta no issue
produziria. Scripts: `02_build_crosswalk.R` (lê o xlsx do IBGE), `03_compare_uf.R <uf>`.
Fonte: `Historico_formacao_Setores_Censitarios_2010_2022.xlsx` (IBGE geoftp, 83 MB, nacional).

## O diagnóstico do issue está correto

| UF | códigos declarados fora da malha publicada | … presentes na coluna PRELIMINAR | … presentes na coluna 2010 |
|---|---:|---:|---:|
| AC | 211 | 211 (100 %) | 74 (35 %) |
| RO | 410 | 410 (100 %) | 242 (59 %) |
| SE | 1 226 | 1 226 (100 %) | 509 (42 %) |

Nacionalmente: 452 338 códigos preliminares distintos; 37 550 não existem na malha publicada;
431 436 mapeiam para 1 setor publicado, 20 902 para 2+. **218** códigos preliminares coincidem com
um código de 2010 de *outro* setor — o único cenário em que a leitura "é código de 2010" erraria
por construção. Nenhum ponto de AC carrega um desses 218.

## Mas o setor final quase não muda

| UF | pontos | concordam | discordam | % discordância |
|---|---:|---:|---:|---:|
| AC | 373 843 | 372 878 | 965 | 0,26 % |
| RO | 459 607* | 458 129 | 1 478 | 0,32 % |
| SE | 1 178 377 | 1 169 204 | 9 173 | 0,78 % |

Passos 1 e 2 concordam em 100 %. As discordâncias estão nos passos 3 e 4 (geométricos). Em
**todas** as discordâncias, salvo 2 em SE, o ponto está **dentro** do setor atual e **fora** do
setor proposto (mediana 3–42 m da borda). Ou seja: a lógica proposta, ao restringir os candidatos aos
sucessores do código preliminar, escolhe um vizinho quando o ponto cai num setor que não é
sucessor — o passo 4 atual (join `within` em toda a UF) já acerta esses casos.

O risco teórico do passo 3 (candidatos derivados do código de 2010 errado) **não se materializou**:
zero casos em que o setor atual não contém o ponto e o proposto contém.

## O que a troca compraria

Não é correção — é limpeza e desempenho. A chave preliminar resolve tabularmente muito mais pontos
(SE: passo 2 iria de 33 023 para 121 341) e encolhe o join espacial de toda a UF. Se adotada, deve
manter o passo 4 (`within` em toda a UF) como árbitro **antes** do "candidato mais próximo", senão
perde os ~0,3–0,8 % acima.

\* RO: o CNEFE hoje no datalake tem 877 585 `code_address` distintos para a UF, mas o parquet em
`data/relacao_endereco_setor/` tem 459 607 — 417 978 endereços sem saída. Achado lateral, a
investigar (vintage do CNEFE?). Os percentuais acima usam só os endereços com saída.

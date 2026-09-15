# Plano — issue reprodutível: pontos do CNEFE fora do seu setor censitário

**Status:** EXECUTADO PARCIALMENTE em 2026-09-10 — 5 de 27 UFs (RO, AC, AM, RR, PA). Reexecutar apos a correcao da malha e a rodada nacional. Artefato: quality_reports/issues/2026-09-10_pontos-fora-do-setor/
**Data:** 2026-09-10
**Escopo:** documento de issue + script reprodutível, cobertura **nacional** (27 UFs)

---

## Context

`identificar_setores()` atribui um setor a cada endereço do CNEFE em cinco tentativas. Nem todas
garantem contenção geométrica: as tentativas 1 e 2 herdam o código declarado pelo próprio CNEFE e a
tentativa 5 atribui o setor **mais próximo** dentro do município. Medição preliminar em RR mostrou
**2,92 %** dos pontos fora do polígono do seu setor, com distribuição **bimodal** — um modo de
precisão de borda (mediana 3,8 m) e um segundo grupo entre 100 m e 1 km.

Este plano descreve o artefato que documenta esse fenômeno de forma **reprodutível e nacional**,
para virar issue no repositório. O documento precisa responder, com números:

1. Quantos pontos do CNEFE caem fora do setor que lhes foi atribuído, e a que distância.
2. Como isso varia por **`nv_geo_coord`** (nível de precisão da coordenada).
3. Como isso varia conforme o setor seja **original** (declarado pelo CNEFE) ou **atribuído por
   correção** (recuperado geometricamente pelo pipeline).

---

## Pré-condição bloqueante — ler antes de começar

O script **não** acessa a rede do IPEA: ele lê apenas parquets já gravados em `data/`
(`cnefe_padrao_geocodebr/` para `lon`/`lat`/`nv_geo_coord`, `relacao_endereco_setor/` para
`code_sector`/`step`, e `census_tracts_2022.parquet` para a malha). Bom para reprodutibilidade —
mas significa que **esses arquivos precisam existir para as 27 UFs**.

Hoje existem **5** (RO, AC, AM, RR, PA).

### Só três targets são necessários — `agregacao` **não** é um deles

Correção de uma versão anterior deste plano, que dava `tar_make()` completo como pré-condição.
O diagnóstico lê `census_tracts_2022.parquet`, `cnefe_padrao_geocodebr/` e
`relacao_endereco_setor/`. Esses arquivos vêm de três targets:

| target | precisa? | por quê |
|---|---|---|
| `census_tracts_2022` | **sim** | a malha contra a qual se testa contenção |
| `padronizacao` | **sim** | `lon`, `lat`, `nv_geo_coord` |
| `identificacao_setor` | **sim** | `code_sector`, `code_sector_rejeitado`, `step` |
| `agregacao` | **não** | o diagnóstico é por endereço, não por grupo agregado |
| `uniao_agregados` | **não** | idem |

Isso muda a ordem de grandeza do custo. Nas 5 UFs atuais: `padronizacao` 3m03s e
`identificacao_setor` 3m45s, contra **1h23m** de `agregacao` na mesma rodada. Ou seja, o caminho
essencial custa ~8 % do tempo de uma execução completa.

```r
# roda só o necessário para o diagnóstico
targets::tar_make(names = c(census_tracts_2022, padronizacao, identificacao_setor))
```

Sequência para a versão nacional:

```
1. corrigir a malha de setores          [FEITO em 2026-09-10, verificado]
2. codigo_uf de volta para as 27 UFs em _targets.R
3. tar_make(names = c(census_tracts_2022, padronizacao, identificacao_setor))
   -> NAO rodar agregacao/uniao_agregados: nao entram no diagnostico
4. Rscript .../diagnostico.R  +  quarto render .../pontos-fora-do-setor.qmd
```

`agregacao` e `uniao_agregados` continuam desatualizados depois disso, e tudo bem: são as tabelas
publicadas do `{geocodebr}`, não insumo deste documento. Rodá-los é decisão separada.

Rodar o script antes do passo 3 produz um resultado de 5 UFs. O script **deve** detectar e declarar
a cobertura, nunca apresentar um subconjunto como nacional
(`[LEARN:pipeline]` em MEMORY.md sobre não reportar execução parcial como nacional).

---

## Entregáveis

```
quality_reports/issues/2026-XX-XX_pontos-fora-do-setor/
├── pontos-fora-do-setor.qmd     # fonte: código + texto, renderiza para .md
├── pontos-fora-do-setor.md      # o documento da issue (código, resultados, figura)
├── diagnostico.R                # etapa pesada, roda uma vez por UF e salva os agregados
├── _resultados/
│   ├── resumo_uf.csv            # uma linha por UF x nv_geo_coord x origem_setor
│   └── histograma_dist.csv      # contagens em bins log de dist_metros
└── figuras/
    └── dist_metros_densidade.png
```

**Por que duas etapas.** `diagnostico.R` faz a conta cara (dezenas de milhões de pontos) e grava
agregados pequenos; o `.qmd` lê só os agregados e renderiza em segundos. Assim o documento pode ser
re-renderizado sem repetir horas de cálculo, e os números do texto **não podem divergir** do que o
script produziu — eles são lidos dos mesmos CSVs. Quarto 1.10.18 está disponível nesta máquina.

---

## O que o script mede

Reaproveita a função de produção, **não** duplica a lógica:

```r
ajustar_pontos_fora_do_setor(df, con, "setores", dist_max_metros = Inf)
```

Com `dist_max_metros = Inf` nada é rejeitado e **todo** ponto fora recebe `dist_metros` medida — é
medição pura, sem a política de 1 km, e ainda assim exercita exatamente o código que roda em
produção. Pontos dentro saem com `dist_metros = 0`.

### Dimensão 1 — `nv_geo_coord`

Os 6 níveis existem nos dados (5 UFs: nível 1 = 96,15 %, 2 = 3,40 %, 3 = 0,32 %, 4 = 0,07 %,
5 = 0,03 %, 6 = 0,04 %). O repositório documenta apenas dois deles (`agregacao.R:62-68`):
**5 = localidade** (semelhante a bairro) e **6 = setor censitário**. O documento **não** vai inventar
definição para 1–4: cita a fonte do IBGE ou deixa como "níveis mais precisos, definição na
documentação do CNEFE".

Gancho analítico que vale destacar: um ponto de **nível 6** é o centróide do próprio setor, logo
deveria estar dentro dele por construção. Nível 6 fora do setor é evidência forte de **código de
setor errado**, não de coordenada imprecisa — e o mesmo argumento, mais fraco, vale para o nível 5.

### Dimensão 2 — setor original vs. atribuído por correção

Vem da coluna `step`:

| `step` | origem do setor | classificação |
|---|---|---|
| 1 | código de 2022 declarado pelo CNEFE | **original** |
| 2 | código de 2010 do CNEFE, traduzido pelo crosswalk 1:1 | **original** (identidade vem do CNEFE) |
| 3 | crosswalk 1:N, setor mais próximo | corrigido |
| 4 | join espacial `within` | corrigido |
| 5 | setor mais próximo no município | corrigido |

O documento apresenta **os cinco steps separados e também o colapso 2×**, deixando explícito que
enquadrar o step 2 como "original" é uma escolha (a identidade do setor vem do CNEFE; só o código
foi traduzido). Assim o leitor pode reagrupar sem refazer a conta.

**Controle embutido:** o step 4 atribui por contenção, logo **tem de dar 0 % fora**. Se der
diferente de zero, o defeito está na medição, não nos dados. Isso vai explícito no documento como
teste de sanidade — em RR deu exatamente 0.

---

## Escala e memória

CNEFE nacional tem ~100 M de endereços; não dá para segurar todas as distâncias em memória para uma
densidade. Estratégia:

- Laço **por UF**: lê, mede, agrega, descarta os pontos, passa para a próxima. Memória limitada a
  uma UF por vez.
- `resumo_uf.csv`: contagens e quantis por `UF × nv_geo_coord × step`.
- `histograma_dist.csv`: contagens em **bins log-espaçados** (de 1 mm a 100 km, ~20 bins por
  década). Somar histogramas entre UFs é exato e a densidade é reconstruída a partir deles — melhor
  que amostrar, porque é determinístico e reproduzível.
- Progresso com `cli::cli_progress_step()` por UF; sem `print()`/`cat()`.

---

## Figura

Densidade de `dist_metros` **apenas dos pontos fora** (os de dentro são 0 e dominariam tudo), em
**escala log** — a variação em RR cobre cinco ordens de grandeza, e em escala linear o gráfico é um
pico único colado no zero. Reaproveita o estilo já validado em
`figures/dist_deslocamento_setor_RR.png`, com dois painéis facetados:

- facetado por `nv_geo_coord`
- facetado por origem do setor (original vs corrigido)

Linhas de referência na mediana e em 1 km (o teto de política adotado em produção).

---

## Estrutura do documento (`.md`)

1. **Resumo** — uma tabela: % fora, mediana e p90 da distância, nacional.
2. **O que é o problema** — por que tentativas 1–2 e 5 não garantem contenção.
3. **Como reproduzir** — pré-condições (as 27 UFs em `data/`), comando único.
4. **Código** — `diagnostico.R` embutido em bloco, mais a chamada com `dist_max_metros = Inf`.
5. **Resultados** — tabelas por `nv_geo_coord`, por `step`, e o cruzamento das duas.
6. **Figura** — densidade de `dist_metros`.
7. **Leitura dos resultados** — incluindo o controle do step 4 e o argumento do nível 6.
8. **Consequências conhecidas** — a interação com INV-9: sem setor não há `area_km2`, e
   `cnefe[nv_geo_coord <= 4 | (nv_geo_coord %in% 5:6 & area_km2 <= 0.1)]` (`agregacao.R:70`) avalia
   `NA` e o `data.table` **descarta** a linha. Medido em RR: 212 dos 959 rejeitados. Entra aqui
   porque é exatamente uma interação `nv_geo_coord` × setor ausente.
9. **Limitações** — cobertura declarada, versão da malha, `versao_dados`, data.

---

## Verificação

1. `parse()` do `.R` e do `.qmd`.
2. **Ensaio em 1 UF (RR)** antes de soltar nas 27: confere que o pipeline do script fecha —
   `dentro + fora == total`, step 4 com 0 % fora, e o total por UF batendo com `nrow()` do parquet.
3. Reconciliação: soma do `histograma_dist.csv` == número de pontos fora em `resumo_uf.csv`.
4. Cobertura declarada no documento == UFs efetivamente encontradas em `data/`.
5. Renderizar o `.qmd` e conferir que a figura e as tabelas aparecem no `.md`.
6. Confidencialidade: o documento só publica **agregados**. Nenhuma linha de microdado, nenhum
   endereço, nenhuma coordenada individual (`.claude/rules/confidential-data.md`).

---

## Decisões tomadas (fechadas em 2026-09-10 — não reabrir sem motivo)

1. **Formato:** `.qmd` renderizando para `.md`. Quarto 1.10.18 está nesta máquina e é a única forma
   de garantir que código, resultados e figura no documento venham da mesma execução. Se o Quarto
   sair do ambiente, o plano B é um `.R` que escreve o `.md` por `glue` — mesma estrutura de saída.
2. **Step 2 conta como "original".** A identidade do setor vem do CNEFE; o crosswalk só traduziu o
   código de 2010 para 2022. O documento mostra os cinco steps separados de qualquer forma, então
   quem discordar reagrupa sem refazer a conta.
3. **Somente o estado depois da correção da malha.** Um antes/depois exigiria uma execução nacional
   com a malha antiga (horas) para um resultado que já sabemos qualitativamente. Os 914 setores
   multipart entram como contexto histórico, com o número medido em 2026-09-10.

---

## Esqueleto de implementação

### `diagnostico.R`

```r
# roda uma vez, por UF, e grava agregados pequenos.
#   Rscript quality_reports/issues/<data>_pontos-fora-do-setor/diagnostico.R

BINS <- 10^seq(-3, 5, by = 0.05)   # 1 mm a 100 km, 20 bins por decada

# 1. descobre a cobertura real, nao assume 27
ufs <- descobrir_ufs_disponiveis()          # cruza relacao_endereco_setor x padronizacao
                                            # devolve tambem as que faltam, para o documento

# 2. laco por UF; memoria limitada a uma UF por vez
for (uf in ufs$disponiveis) {
  rel  <- arrow::read_parquet(rel_path(uf))                  # code_address, code_sector, step
  pad  <- arrow::read_parquet(pad_path(uf),                  # + lon, lat, nv_geo_coord
            col_select = c("code_address", "lon", "lat", "nv_geo_coord")) |> unique()
  df   <- dplyr::left_join(rel, pad, by = "code_address")

  setores <- duckspatial::ddbs_open_dataset(malha) |>
    dplyr::filter(code_state == uf_codigo) |> duckspatial::ddbs_collect()

  con <- duckspatial::ddbs_create_conn("tempdir")
  on.exit(duckdb::dbDisconnect(con), add = TRUE)
  duckspatial::ddbs_write_table(con, setores, "setores", overwrite = TRUE, quiet = TRUE)

  # medicao pura: Inf desliga a politica de 1 km, nada e rejeitado
  res <- ajustar_pontos_fora_do_setor(df, con, "setores", dist_max_metros = Inf)

  acumular_resumo(res, uf)        # -> resumo_uf.csv
  acumular_histograma(res, BINS)  # -> histograma_dist.csv
}
```

`ajustar_pontos_fora_do_setor()` vem de `R/identificacao_setor.R` via `source()`. **Não** duplicar a
lógica: se a medição divergir da produção, o documento deixa de descrever o pipeline real.

### `_resultados/resumo_uf.csv`

Uma linha por `uf × nv_geo_coord × step`:

| coluna | conteúdo |
|---|---|
| `uf`, `nv_geo_coord`, `step` | chaves |
| `origem_setor` | `"original"` (steps 1–2) / `"corrigido"` (3–5) |
| `n_pontos`, `n_fora`, `pct_fora` | contagens |
| `dist_p50`, `dist_p90`, `dist_p99`, `dist_max` | quantis **só dos pontos fora** |
| `n_acima_1km` | quantos passariam do teto de produção |
| `n_sem_setor` | código de setor sem polígono na malha |

### `_resultados/histograma_dist.csv`

`uf × nv_geo_coord × origem_setor × bin_inferior × n`. Somar entre UFs é exato; a densidade da
figura é reconstruída daí, sem amostragem e sem guardar as distâncias.

### Tabelas do documento

- T1 — nacional: % fora, mediana, p90 (a manchete).
- T2 — por `nv_geo_coord` (6 linhas), com a leitura do nível 6.
- T3 — por `step` (5 linhas), com o controle do step 4 em destaque.
- T4 — cruzamento `nv_geo_coord × origem_setor`.
- T5 — por UF, ordenada por `pct_fora` (mostra se o problema é nacional ou concentrado).

---
## Fora de escopo

- Rodar o pipeline (é pré-condição, feita por você, com aprovação explícita).
- Corrigir a malha de setores (projeto separado).
- Mudar a política de 1 km ou o filtro INV-9 — o documento mede e descreve, não altera.

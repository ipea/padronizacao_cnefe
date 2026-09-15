# Plano — snap de pontos do CNEFE que caem fora do setor atribuído

**Status:** COMPLETED — implementado e verificado em 2026-09-10; pipeline **não** re-executado (exige aprovação)
**Data:** 2026-09-10
**Arquivos:** `R/identificacao_setor.R` (novo passo + nova função de apoio), `R/agregacao.R` (wiring)

---

## Context

`identificar_setores()` atribui um setor censitário de 2022 a cada endereço do CNEFE em cinco
tentativas sucessivas (código já de 22; crosswalk 2010→2022 one-to-one; crosswalk one-to-many pelo
setor mais próximo; join espacial `within`; setor mais próximo no município). As tentativas 1 e 2
são puramente **tabulares** — herdam o código de setor declarado no próprio CNEFE — e a tentativa 5
atribui por *proximidade*, não por contenção. Consequência: parte dos pontos termina com um
`code_sector` cujo polígono **não contém o ponto**.

O objetivo deste plano é fechar essa inconsistência: detectar todo ponto que caia fora do polígono
do seu setor e deslocá-lo (*snap*) para o ponto mais próximo da **borda** desse polígono, de modo
que a relação ponto↔setor passe a ser geometricamente coerente. O resultado alimenta as tabelas de
referência do `{geocodebr}`, onde uma coordenada fora do setor declarado é um defeito visível.

### Decisões do usuário (2026-09-10) — registradas para não serem re-propostas

1. **Wiring completo.** As coordenadas ajustadas entram em `relacao_endereco_setor` **e**
   `agregar_cnefe()` passa a lê-las de lá, em vez de usar as de `padronizacao`. Sem isso o snap
   seria inerte.
2. **Escopo: todos os pontos**, das cinco tentativas — inclusive 1 e 2, onde o código de setor vem
   do CNEFE e nunca foi verificado geometricamente. Assume-se o **código do setor como
   autoritativo** e move-se o ponto.
3. **Coluna de distância** entre a coordenada original e a ajustada, em metros.
4. **Limite de 1 km com consequência** (revisto em 2026-09-10, depois da medição em RR): até 1 km o
   ponto é deslocado para a borda; **acima de 1 km o ponto não é deslocado** — a coordenada original
   é preservada e o `code_sector` vira **`NA`**. Distância grande indica setor atribuído errado, não
   coordenada imprecisa, e deslocar nesse caso fabricaria uma localização de aparência precisa.
   `cli::cli_warn()` informa quantos pontos caíram nesse caso. Nada é descartado em
   `identificar_setores()`; `dist_metros` guarda a distância medida em todos os casos, logo
   `is.na(code_sector) & dist_metros > 0` identifica os rejeitados.
5. **duckspatial onde existir wrapper; SQL duckdb onde não existir.**

---

## Nova função de apoio — `ajustar_pontos_fora_do_setor()`

Em `R/identificacao_setor.R`, abaixo de `identificar_setores()`.

```r
ajustar_pontos_fora_do_setor <- function(df,
                                         con,
                                         tabela_setores = "setores",
                                         dist_aviso_metros = 1000) { ... }
```

- `df`: `code_address`, `code_sector`, `lon`, `lat` (coordenadas originais).
- Devolve `df` com `lon`/`lat` **ajustados** e duas colunas novas: `dist_metros` (0 para quem já
  estava dentro) e `ajustado` (lógico).

### Passo 1 — dissolver as partes do setor (obrigatório, não opcional)

A tabela `setores` no duckdb carrega **duas** fontes de linhas repetidas por `code_tract`:

- os 914 setores multipart da malha 2022 (um registro por parte — questão que o usuário tratará em
  projeto separado);
- o fan-out do `left_join` com o crosswalk em `identificacao_setor.R:148–152`.

Sem dissolver, um ponto que está dentro da *parte B* do seu próprio setor seria classificado como
fora da *parte A* e deslocado **indevidamente**. Dissolver com
`duckspatial::ddbs_union_agg(by = "code_tract")`; se a semântica do wrapper não cooperar, cair para
`SELECT code_tract, ST_Union_Agg(geometry) AS geometry ... GROUP BY code_tract`.

### Passo 2 — testar contenção e deslocar, em uma passada

Núcleo em SQL (não há wrapper `ddbs_*` para ponto-mais-próximo):

```sql
WITH j AS (
  SELECT p.code_address, p.geometry AS g_ponto, s.geometry AS g_setor,
         ST_CoveredBy(p.geometry, s.geometry) AS dentro
  FROM pontos p
  LEFT JOIN setores_dissolvidos s
    ON CAST(p.code_sector AS BIGINT) = CAST(s.code_tract AS BIGINT)
),
ajuste AS (
  SELECT *,
         CASE WHEN dentro OR g_setor IS NULL THEN g_ponto
              ELSE ST_ClosestPoint(ST_Boundary(g_setor), g_ponto) END AS g_final
  FROM j
)
SELECT code_address,
       ST_X(g_final) AS lon,
       ST_Y(g_final) AS lat,
       COALESCE(NOT dentro, FALSE) AS ajustado,
       CASE WHEN dentro OR g_setor IS NULL THEN 0.0
            ELSE ST_Distance_Sphere(g_ponto, g_final) END AS dist_metros
FROM ajuste;
```

Notas de implementação que importam:

- **`ST_CoveredBy`, não `ST_Within`** — ponto exatamente sobre a borda conta como dentro, logo não é
  marcado como `ajustado` nem deslocado para si mesmo.
- **`ST_Distance_Sphere`** devolve **metros**; `ST_Distance` em coordenadas geográficas devolveria
  graus. Mantém INV-8 (distância em lonlat, nunca em metros projetados).
- **Cast para `BIGINT` no join.** Os códigos de setor são inteiros de 15 dígitos guardados como
  `double`; o cast evita comparar doubles (regra da casa: nunca `==` entre doubles), e é exato
  porque 15 dígitos < 2^53.
- O join é **equi-join por código de setor**, não join espacial — hash join seguido de um
  `ST_CoveredBy` por linha. É por isso que o passo é barato mesmo com milhões de pontos.
- `g_setor IS NULL` (código de setor sem polígono na malha da UF) é caso real: o ponto fica
  **intocado**, `ajustado = FALSE`, e a função informa a contagem. Não é erro fatal.

### Passo 3 — diagnóstico

`cli::cli_inform()` com quantos pontos foram deslocados e a distribuição da distância;
`cli::cli_warn()` nomeando quantos passaram de `dist_aviso_metros` e a distância máxima — a
advertência fica registrada em `tar_meta(fields = "warnings")`.

---

## Mudanças em `identificar_setores()`

1. Após montar `df_final` (hoje linhas 318–321) e **antes** do `arrow::write_parquet()` (linha 338):
   anexar as coordenadas originais vindas de `cnefe` (`code_address`, `lon`, `lat` — `cnefe` ainda
   está em escopo e tem as duas colunas), com **guarda de fan-out**: se o join alterar o número de
   linhas, `stop()`. Em seguida chamar `ajustar_pontos_fora_do_setor()`.
2. A conexão `con` e a tabela `setores` já existem desde as linhas 155–158 e são criadas
   incondicionalmente — nada novo a abrir ou fechar.
3. Saída de `relacao_endereco_setor` passa de 4 para 7 colunas: `code_address`, `code_sector`,
   `step`, `code_state`, `lon`, `lat`, `dist_metros`, `ajustado`.

**Não** declarar `arrow::schema()` nesta escrita neste plano. O `write_parquet()` atual já infere
tipos (desvio conhecido da regra da casa); fixar o schema agora mudaria também os tipos das colunas
antigas (`code_address`, `code_sector`) e poderia alterar o join em `agregar_cnefe()`. Fica como item
separado.

---

## Mudança em `R/agregacao.R` (o wiring — decisão 1)

`agregacao.R:18–22` hoje traz só o código do setor:

```r
cnefe[setores, on = c(code_address = "code_address"), cod_setor := i.code_sector]
```

Passa a trazer também as coordenadas ajustadas, sobrescrevendo as de `padronizacao`:

```r
cnefe[setores, on = c(code_address = "code_address"),
      `:=`(cod_setor = i.code_sector, lon = i.lon, lat = i.lat)]
```

Consequência a aceitar explicitamente: **toda coordenada publicada passa a vir de
`identificacao_setor`**, não de `padronizacao`. Para os pontos que já estavam dentro do setor o
valor não muda (o round-trip `lon/lat → POINT → ST_X/ST_Y` preserva o double) — isso será verificado,
não presumido.

---

## Consequências de custo

Tocar `identificar_setores()` e `agregar_cnefe()` invalida `identificacao_setor` → `agregacao` →
`uniao_agregados`: **≈14,5 h de tempo de branch** nas 5 UFs atuais. É inevitável neste plano, já que
a decisão 1 exige a mudança em `agregacao.R`. Convém rodar junto com a próxima execução intencional
(por exemplo ao expandir para as 27 UFs), e não como execução isolada.

---

## Verificação

1. `parse()` do arquivo — `tar_validate()` **não** valida corpo de função (ver MEMORY.md).
2. `Rscript -e "targets::tar_validate()"` limpo; `tar_outdated()` reportado.
3. **Teste sintético sem dado do IPEA** (não exige rede IPEA): polígono quadrado conhecido + um
   ponto dentro, um fora, um exatamente na borda, e um com `code_sector` inexistente. Asserções:
   o ponto de fora cai sobre a borda; `dist_metros` bate com `ST_Distance_Sphere` calculado à parte;
   o ponto de borda não é marcado `ajustado`; o órfão fica intocado.
4. **Teste com dado real, somente leitura, sem rodar o pipeline:** rodar a função de apoio sobre o
   `relacao_endereco_setor/2022/14_RR.parquet` já existente, juntando `lon`/`lat` do
   `cnefe_padrao_geocodebr` de RR e a malha de `census_tracts_2022.parquet`. Reportar quantos pontos
   caem fora, a distribuição da distância e quantos passam de 1 km — isso dimensiona o problema antes
   de qualquer re-execução.
5. Verificar que, para pontos já dentro, `lon`/`lat` saem **idênticos** aos originais.
6. Execução do pipeline **somente com aprovação explícita**, escopo mais estreito primeiro.

---

## Fora de escopo

- Corrigir os 914 setores multipart na malha (projeto separado, decidido pelo usuário) — aqui apenas
  dissolvemos em memória.
- `setDTthreads(1)` em `identificar_setores()` (item aberto em MEMORY.md).
- Declarar `arrow::schema()` na escrita de `relacao_endereco_setor`.
- Itens abertos anteriores: branches AM/PA marcadas outdated; aviso many-to-many do join na linha 148.

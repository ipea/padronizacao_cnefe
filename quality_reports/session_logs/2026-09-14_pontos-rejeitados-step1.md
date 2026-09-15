# Session Log — 2026-09-14 — Inspeção dos 6.104 pontos rejeitados do step 1

**Objetivo:** gravar um parquet com os 6.104 endereços que o step 1 de `identificar_setores()`
resolveu e que `ajustar_pontos_fora_do_setor()` rejeitou por estarem a mais de 1 km do setor
declarado, e procurar padrão neles (UF, município, etc.).

**Nada no pipeline foi alterado.** `R/` e `_targets.R` seguem como estavam no início da sessão.
Todo o trabalho lê parquets já gravados em `data/`.

## Artefatos

```
quality_reports/issues/2026-09-14_pontos-rejeitados-step1/
├── extrair.R                      # varre as 27 UFs, extrai os rejeitados do step 1 (~2 min)
├── espacializar.R                 # acha o setor de 2022 que de fato contém cada ponto (~30 s)
├── diagnostico.R                  # agrega em _resultados/*.csv (~90 s)
├── pontos-rejeitados-step1.qmd    # fonte do relatório
├── pontos-rejeitados-step1.md     # o relatório renderizado
├── _resultados/*.csv              # agregados (versionáveis)
└── figuras/*.png

data/diagnostico/pontos_rejeitados_step1.parquet   # MICRODADO, gitignored
```

## Achados

1. **Todos os 6.104 caem dentro de algum setor de 2022** — nenhum fora da malha. Não é coordenada
   corrompida.
2. **O erro é sempre intramunicipal.** O município embutido no código declarado bate com o
   município do endereço em 6.104/6.104. Em 97,4 % dos casos o setor que contém o ponto está no
   mesmo distrito *e* subdistrito do declarado — só os 4 últimos dígitos diferem.
3. **A coordenada é boa:** 95,6 % dos rejeitados são `nv_geo_coord == 1`, com lift 1,0 contra a
   composição nacional do CNEFE. Diagnóstico: **código de setor errado**, não coordenada imprecisa.
4. **Níveis 5 e 6 têm lift 40× e 260×** — sobre-representados, e são exatamente os dois que INV-9
   (`agregacao.R:67`) já trata como suspeitos. Confirmação independente daquele corte.
5. **Nível 2 tem zero rejeições** em 6.035.883 endereços (5,7 % do CNEFE). Sem explicação a partir
   dos dados em `data/` — fica como pergunta aberta contra a documentação do CNEFE.
6. **RR é outlier de 40×:** 415 rejeições por 100 mil endereços do step 1, contra 6,2 nacional.
   DF tem zero; SP tem 18 em 21 milhões.
7. **Concentração:** 369 municípios, 10 deles respondem por 25 %; 587 setores, 31 com 100 % dos
   endereços rejeitados (quase todos em Amajari e Alto Alegre, RR).
8. **Assinatura rural:** o setor declarado tem mediana 1,33 km²; o que contém o ponto, 42,4 km²
   (32×). Endereço rural carregando o código de um setor pequeno próximo.
9. **Os 45 que cruzam fronteira municipal** caem em municípios que de fato fazem divisa (testado
   com `ST_Intersects` sobre polígonos municipais dissolvidos, 18/18 pares). Duas exceções ficam
   longe demais para ser borda: Messias Targino→Janduís (RN, 8,9 km) e Normandia→Uiramutã (RR, 3,6 km).
10. **O teto de 1 km não é um penhasco.** 9,16 % dos pontos do step 1 caem fora do seu setor, mas a
    massa está a menos de 10 m. A cauda decai suave: 500 m rejeitaria 19.234; 2 km, 2.214. O número
    6.104 é consequência da política, não propriedade dos dados.

## Hipótese testada e rejeitada

`nv_geo_coord == 6` significa "coordenada = centróide de setor", então esperava-se que esses 214
pontos fossem o centróide de um setor vizinho. Não são: só 6 dos 214 estão a menos de 100 m do
centróide do setor que os contém, e nenhum do centróide do setor declarado.

## Questões em aberto

- Por que o nível 2 não produz nenhuma rejeição?
- Os 31 setores 100 % rejeitados valem uma inspeção individual — parecem erro sistemático de
  codificação do CNEFE em campo, não ruído.
- RR merece investigação própria: concentra 15,7 % das rejeições com 0,24 % dos endereços.

## Notas de ambiente

- `renv` está ativo na raiz do repositório mas a biblioteca está **incompleta** (`arrow`,
  `data.table` etc. não instalados nela). Scripts rodam a partir de um subdiretório, onde o
  `.Rprofile` do renv não é carregado e a biblioteca do usuário vale. Foi assim que os relatórios
  anteriores em `quality_reports/issues/` foram gerados.
- `quarto` não está no PATH. O binário utilizável é
  `C:\Users\r1701707\AppData\Local\Programs\Positron\resources\app\quarto\bin\quarto.cmd` — o do
  RStudio está sob um caminho com espaços e o `quarto.cmd` quebra ao resolver o `deno.exe`.
- R nesta máquina é **4.5.1**, não 4.6.0 como diz `CLAUDE.md` / `MEMORY.md`.

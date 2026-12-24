# 3_cache — Agente do zero: cache de contexto (prompt caching)

Este bloco é a **continuação** do [`2_tools`](../2_tools/README.md). Até aqui o
app reenvia o contexto inteiro e as tools a cada chamada. Agora vamos entender
como o provedor **aproveita partes repetidas** desse envio: o *prompt caching*.

---

## Arquitetura

```mermaid
flowchart TD
    App["Nosso app"]
    OR["OpenRouter"]
    LLM["Modelo (LLM)"]
    Cache[("Cache do provedor <br/> (prefixo de tokens)")]

    App -->|"POST: system + tools + histórico <br/> (prefixo idêntico)"| OR
    OR --> LLM
    LLM -->|"processa os tokens <br/> e grava o prefixo"| Cache
    LLM -->|"resposta JSON"| OR
    OR --> App

    App -->|"POST seguinte: mesmo prefixo <br/> + mensagem nova no fim"| OR
    OR --> Cache
    Cache -->|"cache hit: reaproveita <br/> os tokens do prefixo"| LLM
    LLM -->|"resposta + <br/> usage.prompt_tokens_details.cached_tokens"| App
```

> O desenho novo em relação ao `2_tools` é o **Cache** entre o provedor e o
> modelo: o prefixo que não mudou é reaproveitado.

---

## Por que existe o cache?

Toda chamada de chat completion manda o **contexto inteiro**: mensagem
`system`, descrição das `tools` e todo o histórico da conversa. O modelo é
stateless, então em cada chamada esses tokens são processados de novo — mesmo
que 99% deles sejam idênticos à chamada anterior.

O prompt caching é o provedor guardar o resultado do processamento de um
**prefixo** do prompt e reutilizá-lo na próxima chamada, reduzindo custo e
latência.

---

## Como funciona

- O cache funciona por **prefixo**: a partir do **primeiro token** do request.
  O provedor guarda o estado dos tokens iniciais (tudo o que vem *antes* de
  uma quebra) e, se a próxima chamada começar exatamente igual, reaproveita.
- **Tem que ser idêntico**: ordem das mensagens, texto, definição das `tools`,
  espaços, etc. Qualquer diferença no meio do caminho faz o cache parar ali —
  o que vem depois da diferença já não é reaproveitado.
- Por isso a ordem importa: **conteúdo fixo primeiro** (system, tools,
  documentos), **conteúdo variável depois** (mensagens novas do usuário).
- No nosso loop dos blocos 1 e 2 isso acontece naturalmente: o `system` e as
  `tools` ficam no começo e o histórico só **cresce no fim**, então o prefixo
  anterior continua idêntico.
- O cache tem **expiração** (TTL): passado um tempo sem uso, o provedor
  descarta e a próxima chamada processa tudo do zero.
- Nem todo modelo/provedor suporta cache; quando suporta, ele aparece no
  `usage` da resposta.

### Como saber se houve cache hit

Na resposta, dentro de `usage`, vem `prompt_tokens_details`:

```json
{
  "usage": {
    "prompt_tokens": 50,
    "completion_tokens": 20,
    "total_tokens": 70,
    "prompt_tokens_details": {
      "cached_tokens": 32,
      "cache_write_tokens": 0
    }
  }
}
```

- **`cached_tokens`** — quantos tokens do prompt vieram do cache (custo menor,
  resposta mais rápida). Se vier `0`, não houve aproveitamento.
- **`cache_write_tokens`** — quantos tokens foram gravados no cache para a
  próxima chamada.

O total de tokens do prompt continua em `prompt_tokens`; `cached_tokens` é só
o detalhamento de quanto disso foi reaproveitado.

---

## Na prática: mandando o Gênesis inteiro

Para ver o cache funcionando de verdade, o prefixo precisa ser grande — o
provedor só cacheia a partir de um mínimo de tokens. Fizemos o teste enviando
o **livro de Gênesis inteiro** (tradução Almeida, 50 capítulos, 187.446
caracteres) em uma única mensagem, com a pergunta "Quantos capítulos tem o
livro de Gênesis?", e repetimos a mesma chamada duas vezes seguidas.

### `deepseek/deepseek-v4.1-flash-1214`

| | Chamada 1 | Chamada 2 |
|---|---|---|
| `prompt_tokens` | 61.760 | 61.760 |
| `cached_tokens` | 0 | **61.696** (99,9%) |
| `completion_tokens` | 36 | 54 |
| custo | $0,0061922 | **$0,0003330** (~18,6× mais barato) |

### `nvidia/nemotron-3.5-lightning:free`

| | Chamada 1 | Chamada 2 |
|---|---|---|
| `prompt_tokens` | 57.722 | 57.722 |
| `cached_tokens` | 0 | **57.024** (98,8%) |
| `completion_tokens` | 632 | 220 |
| custo | $0 | $0 (modelo grátis) |

### O que dá para observar

- Na **1ª chamada** `cached_tokens` é `0`: o provedor processou o prompt inteiro
e gravou o prefixo no cache.
- Na **2ª chamada**, com o prefixo idêntico, quase tudo veio do cache: 61.696
de 61.760 tokens no DeepSeek e 57.024 de 57.722 no NVIDIA.
- Os últimos tokens (o final da pergunta e a formatação) não bateram exatamente
  com o bloco cacheado — só a parte comum do prefixo é reaproveitada.
- A diferença de `prompt_tokens` entre os modelos é só a tokenização (cada
  modelo quebra o texto em tokens de forma diferente).
- No DeepSeek o custo caiu de ~$0,0062 para ~$0,0003; no NVIDIA o custo já era
  zero, então o ganho é só de latência/processamento.

---

## O que muda em relação ao 2_tools

- Nenhuma mudança no request: o cache é do provedor, não uma API que chamamos.
- A response ganha informação de cache em `usage.prompt_tokens_details`.
- Muda a **forma de organizar o contexto**: manter estável o prefixo (system +
  tools + início do histórico) para maximizar cache hits.

---

## Código

A implementação deste bloco está em [`cache.rb`](./cache.rb) e usa apenas a
biblioteca padrão do Ruby (`net/http`, `json` e `uri`).

O que o arquivo faz:

- Mantém o array `MESSAGES` como contexto da conversa (começando com a
  mensagem `system`) e o reenvia inteiro a cada chamada — o prefixo fica
  estável, só crescendo no fim.
- Faz o `POST` para `/chat/completions` com o modelo
  `nvidia/nemotron-3.5-lightning:free`.
- Depois de imprimir a resposta, mostra o que o provedor reportou sobre cache
  no `usage`: `prompt_tokens`, `cached_tokens` e `cache_write_tokens`.

Para rodar:

```bash
export OPENROUTER_API_KEY="sk-or-v1-xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx"
ruby 3_cache/cache.rb
```

# Agentes do zero

Objetivo deste repositório: explicar **como um agente funciona do zero**, sem
usar nenhum SDK, construindo cada parte importante de um agente em um bloco
separado — cada bloco é um projeto próprio, didático e incremental.

A ideia é mostrar os tijolos um a um: desde uma simples chamada de chat
completion até memória, ferramentas e loop de agente, sempre vendo o que
acontece por baixo do capô.

---

## Arquitetura (estado atual)

```mermaid
flowchart LR
    App["Nosso app"]
    OR["OpenRouter<br/>(roteador de modelos)"]
    LLM["Modelo (LLM)<br/>ex.: nvidia/nemotron-3.5-lightning:free"]
    Tool["Função local<br/>(ex.: buscar_clima)"]
    Cache[("Cache do provedor<br/>(prefixo de tokens)")]

    App -->|"POST /api/v1/chat/completions<br/>Authorization: Bearer $OPENROUTER_API_KEY<br/>body: model + messages + tools"| OR
    OR -->|"escolhe o provedor do modelo"| LLM
    LLM -->|"grava prefixo"| Cache
    Cache -->|"reaproveita em cache hit"| LLM
    LLM -->|"resposta JSON"| OR
    OR -->|"content ou tool_calls<br/>(usage.prompt_tokens_details)"| App
    App -->|"executa a função pedida"| Tool
    Tool -->|"resultado"| App
    App -->|"POST com role: tool"| OR
```

> Este desenho cresce a cada bloco concluído.

---

## Blocos

### 1_chat — conectando no OpenRouter

O primeiro tijolo: uma chamada direta de **chat completion** via HTTP, sem SDK,
usando só a API do OpenRouter.

O que mostra:

- Como gerar e usar a API key do OpenRouter (`OPENROUTER_API_KEY`).
- Como é o request (`model` e `messages`) e a response (`choices`, `usage`).
- O que é o **contexto**: a lista inteira de mensagens (`system`, `user`,
  `assistant`) reenviada a cada chamada, já que o modelo não tem memória entre
  requisições.
- O **loop da conversa**: adiciona `user` → envia o contexto inteiro → lê
  `choices[0].message.content` → exibe → anexa como `assistant` → repete.

Arquivos: [`1_chat/README.md`](./1_chat/README.md) e
[`1_chat/chat.rb`](./1_chat/chat.rb).

---

### 2_tools — ferramentas (tool calling)

Continuação do `1_chat`: dar ao modelo a capacidade de **usar ferramentas**
sem que ele execute nada — o modelo só pede a chamada, e o nosso app executa.

O que mostra:

- O campo `tools` no request (`type`, `name`, `description`, `parameters`).
- A resposta com `tool_calls` (`id`, `name`, `arguments`, `finish_reason`).
- O app executando a função local e anexando ao contexto a mensagem com
  `role: "tool"` e `tool_call_id`.
- O segundo request com o contexto + o resultado, gerando a resposta final.

Arquivos: [`2_tools/README.md`](./2_tools/README.md) e
[`2_tools/tool.rb`](./2_tools/tool.rb).

---

### 3_cache — cache de contexto (prompt caching)

Continuação do `2_tools`: entender como o provedor reaproveita um **prefixo
idêntico** do prompt (system + tools + histórico) para reduzir custo e
latência.

O que mostra:

- Cache por prefixo: tem que ser idêntico desde o primeiro token; o conteúdo
  variável fica no fim, o fixo no começo.
- Como ler `usage.prompt_tokens_details` (`cached_tokens` e
  `cache_write_tokens`).
- O experimento com o Gênesis inteiro, comparando a 1ª e a 2ª chamada
  (`cached_tokens` de 0 a ~99% e queda de custo no DeepSeek).

Arquivos: [`3_cache/README.md`](./3_cache/README.md) e
[`3_cache/cache.rb`](./3_cache/cache.rb).

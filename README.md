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
    OR["OpenRouter <br/> (roteador de modelos)"]
    LLM["Modelo (LLM) <br/> ex.: nvidia/nemotron-3.5-lightning:free"]
    Tool["Funções locais <br/> (ex.: buscar_clima, buscar_previsao)"]
    Cache[("Cache do provedor <br/> (prefixo de tokens)")]

    App -->|"POST /api/v1/chat/completions <br/> Authorization: Bearer $OPENROUTER_API_KEY <br/> body: model + messages + tools (+ stream: true)"| OR
    OR -->|"escolhe o provedor do modelo"| LLM
    LLM -->|"grava prefixo"| Cache
    Cache -->|"reaproveita em cache hit"| LLM
    LLM -->|"resposta JSON"| OR
    OR -->|"content, tool_calls ou deltas SSE <br/> (usage.prompt_tokens_details)"| App
    App -->|"tool_calls: executa a função"| Tool
    Tool -->|"resultado (role: tool)"| App
    App -->|"repete o POST (loop do agente)"| OR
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

---

### 4_loop — o loop do agente

Continuação do `3_cache`: juntar as peças num **loop de agente**. Em vez de
uma única rodada de tool, o modelo pode pedir ferramentas quantas vezes
precisar até decidir responder.

O que mostra:

- O ciclo pensar → agir → observar: com `tool_calls`, o app executa e devolve
  o resultado em `role: "tool"`; sem `tool_calls`, vem a resposta final.
- O contexto acumulando a trajetória inteira (pergunta, pedidos, resultados e
  resposta).
- Condição de parada e limite máximo de iterações contra loop infinito.
- Múltiplas ferramentas (`buscar_clima` e `buscar_previsao`).

Arquivos: [`4_loop/README.md`](./4_loop/README.md) e
[`4_loop/loop.rb`](./4_loop/loop.rb).

---

### 5_streaming — streaming de resposta

Continuação do `4_loop`: receber a resposta **aos poucos**, token a token, em
vez de esperar o JSON completo.

O que mostra:

- O request com `stream: true` e a resposta como **Server-Sent Events (SSE)**
  (`data: {...}` até `data: [DONE]`).
- A diferença de `choices[0].delta` (pedaço) para `choices[0].message`
  (resposta inteira) e como somar os `delta.content`.
- O app imprimindo cada pedaço na hora e anexando o texto completo ao
  contexto ao final.
- Por que `tool_calls` em streaming é mais trabalhoso (argumentos fatiados).

Arquivos: [`5_streaming/README.md`](./5_streaming/README.md) e
[`5_streaming/stream.rb`](./5_streaming/stream.rb).

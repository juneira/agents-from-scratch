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

    App -->|"POST /api/v1/chat/completions<br/>Authorization: Bearer $OPENROUTER_API_KEY<br/>body: model + messages + tools"| OR
    OR -->|"escolhe o provedor do modelo"| LLM
    LLM -->|"resposta JSON"| OR
    OR -->|"content ou tool_calls"| App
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

## A fazer (próximos blocos)

- [ ] Memória / persistência de conversa
- [ ] Loop de agente

# 1_chat — Agente do zero: conectando no OpenRouter

Objetivo deste bloco: entender o **primeiro tijolo** de um agente — uma chamada
direta de chat completion via HTTP, **sem SDK**, só com a API do OpenRouter.

---

## Arquitetura

```mermaid
flowchart LR
    App["Nosso app <br/> (sem SDK)"]
    OR["OpenRouter <br/> (roteador de modelos)"]
    LLM["Modelo (LLM) <br/> ex.: openai/gpt-4o-mini"]

    App -->|"POST /api/v1/chat/completions <br/> Authorization: Bearer $OPENROUTER_API_KEY"| OR
    OR -->|"escolhe o provedor do modelo"| LLM
    LLM -->|"resposta JSON"| OR
    OR -->|"choices[0].message.content"| App
```

> Este desenho vai crescer a cada bloco. Por enquanto só existe:
> **app → OpenRouter → modelo**.

---

## Pré-requisitos

- Ter conta no [OpenRouter](https://openrouter.ai).
- Gerar uma **API key** em <https://openrouter.ai/keys> (botão *Create Key*) e
  guardá-la na variável de ambiente `OPENROUTER_API_KEY` — nunca commitar a key
  no repositório.
- O OpenRouter fica em `https://openrouter.ai/api/v1`, e o endpoint usado é o
  de chat completions (`/chat/completions`), compatível com o formato da OpenAI.
- Toda chamada precisa do header `Authorization` com o valor `Bearer` seguido
  da sua API key.

---

## Request

A chamada é um `POST` para o endpoint de chat completions com o corpo em JSON:

```json
{
  "model": "openai/gpt-4o-mini",
  "messages": [
    { "role": "system", "content": "Você é um assistente útil." },
    { "role": "user", "content": "Olá! Quem é você?" }
  ]
}
```

### Campos do corpo

- **`model`** — identificador do modelo que você quer usar, no formato
  `provedor/modelo` (ex.: `openai/gpt-4o-mini`, `anthropic/claude-3.5-sonnet`,
  `google/gemini-2.0-flash-001`). A lista completa está em
  <https://openrouter.ai/models>. É o OpenRouter que escolhe o provedor por
  trás desse identificador.
- **`messages`** — lista ordenada das mensagens da conversa. Cada mensagem tem
  dois campos obrigatórios:
  - **`role`** — quem está falando: `system` (instrução fixa de comportamento),
    `user` (o que você, usuário, envia) ou `assistant` (resposta anterior do
    modelo, útil para manter contexto em conversas multi-turno).
  - **`content`** — o texto da mensagem.

### Headers

- **`Authorization`** — obrigatório; `Bearer` + a API key.
- **`Content-Type`** — obrigatório; `application/json`.
- **`HTTP-Referer`** (opcional) — URL do seu app, recomendado pelo OpenRouter
  para atribuição/ranking.
- **`X-Title`** (opcional) — nome do seu app, também para atribuição.

---

## Response

A resposta é um JSON com os dados da geração:

```json
{
  "id": "gen-...",
  "model": "openai/gpt-4o-mini",
  "choices": [
    {
      "index": 0,
      "message": { "role": "assistant", "content": "Olá! Sou um assistente." },
      "finish_reason": "stop"
    }
  ],
  "usage": {
    "prompt_tokens": 25,
    "completion_tokens": 20,
    "total_tokens": 45
  }
}
```

### Campos

- **`id`** — identificador único daquela geração.
- **`model`** — qual modelo de fato respondeu (o OpenRouter pode resolver o
  identificador para um modelo específico do provedor).
- **`choices`** — lista de respostas geradas (por padrão só uma). Cada item tem:
  - **`index`** — posição da escolha na lista (começa em 0).
  - **`message`** — a mensagem gerada, com `role` (`assistant`) e **`content`**
    (o texto da resposta — é aqui que está o que interessa).
  - **`finish_reason`** — por que a geração terminou; `stop` significa que o
    modelo concluiu naturalmente.
- **`usage`** — consumo de tokens da chamada:
  - **`prompt_tokens`** — tokens enviados no request.
  - **`completion_tokens`** — tokens gerados na resposta.
  - **`total_tokens`** — soma dos dois.

O texto final que você deve exibir/consumir no app é o `content` da primeira
mensagem de `choices` (`choices[0].message.content`).

---

## Como uma conversa acontece?

Um detalhe fundamental: **o modelo não tem memória entre chamadas**. Cada
`POST` é independente — a API não lembra do que foi dito antes. Quem mantém a
conversa "viva" é o seu app, reenviando o histórico a cada chamada. Esse
histórico é o **contexto**.

**O que é o contexto** — é a lista `messages` inteira que vai no request:
  - a mensagem `system` (instrução que define o comportamento do assistente),
  - cada `user` enviado até aqui,
  - cada `assistant` já respondido até aqui.
  Tudo o que o modelo "sabe" sobre a conversa está nesse pacote. Nada fora dele.

**O ciclo de uma conversa:**

1. O app cria o contexto inicial com a mensagem `system`.
2. O usuário digita algo → o app adiciona essa mensagem com `role` `user` ao
   contexto.
3. O app envia o **contexto inteiro** na chamada.
4. A resposta chega → o app usa o `content` da `choices[0].message` (exibe na
   tela) e **anexa essa resposta ao contexto** como uma mensagem com `role`
   `assistant`.
5. No próximo turno, o app adiciona o novo `user` e reenvia o contexto
   **completo** (system + todas as mensagens anteriores + a nova pergunta).

É por isso que o modelo consegue "lembrar" do que foi dito: ele não guardou
nada, o app simplesmente reenviou tudo junto.

**Cuidados com o contexto:**

- Ele cresce a cada turno → o custo em tokens (`usage.prompt_tokens`) também
  cresce, pois o contexto inteiro é cobrado a cada chamada.
- Todos os modelos têm um limite de contexto; quando o histórico passa desse
  limite, é preciso truncar, resumir ou descartar mensagens antigas.
- O `finish_reason` da resposta ajuda a decidir o próximo passo (ex.: `stop` =
  resposta completa; outros valores podem indicar corte por limite de tokens).

### O loop da conversa

```mermaid
flowchart TD
    A["App monta o contexto inicial <br/> system + user"] --> B["POST /chat/completions <br/> envia o contexto inteiro"]
    B --> C["Modelo gera a resposta"]
    C --> D["App lê choices[0].message.content"]
    D --> E["App exibe a resposta"]
    E --> F["App anexa a resposta ao contexto <br/> role: assistant"]
    F --> G["Usuário digita nova mensagem <br/> role: user"]
    G --> B
```

> Nos próximos blocos a arquitetura será ampliada (ex.: memória, ferramentas,
> loop de agente), e o desenho no topo deste README será atualizado.

---

## Código

A implementação deste bloco está em [`chat.rb`](./chat.rb) e usa apenas a
biblioteca padrão do Ruby (`net/http`, `json` e `uri`) — sem SDK.

O que o arquivo faz:

- Lê a API key da variável de ambiente `OPENROUTER_API_KEY`.
- Mantém o array `MESSAGES` como contexto da conversa, começando com a
  mensagem `system`.
- A cada iteração do loop: lê a entrada do usuário, adiciona a mensagem
  `user` ao contexto, monta o `POST` para `/chat/completions` com o modelo
  `nvidia/nemotron-3.5-lightning:free` e o contexto inteiro, lê o
  `choices[0].message.content`, imprime a resposta e a anexa ao contexto como
  `assistant`.

Para rodar (com a variável de ambiente já definida): `ruby 1_chat/chat.rb`.

```bash
export OPENROUTER_API_KEY="sk-or-v1-xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx"
ruby 1_chat/chat.rb
```

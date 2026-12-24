# 2_tools — Agente do zero: tools (ferramentas)

Este bloco é a **continuação** do [`1_chat`](../1_chat/README.md). Lá vimos como
fazer uma chamada de chat completion, o que é request/response e como o
contexto mantém uma conversa. Agora vamos dar ao modelo a capacidade de **usar
ferramentas** — o segundo tijolo de um agente.

---

## Arquitetura

```mermaid
flowchart TD
    App["Nosso app"]
    OR["OpenRouter"]
    LLM["Modelo (LLM)"]
    Tool["Função local <br/> (ex.: buscar_clima)"]

    App -->|"POST /chat/completions <br/> messages + tools"| OR
    OR --> LLM
    LLM -->|"tool_calls: <br/> quer chamar buscar_clima"| OR
    OR -->|"resposta com tool_calls <br/> (sem texto final)"| App
    App -->|"executa a função <br/> com os argumentos recebidos"| Tool
    Tool -->|"resultado"| App
    App -->|"POST com o contexto + <br/> mensagem role: tool"| OR
    OR --> LLM
    LLM -->|"texto final <br/> choices[0].message.content"| OR
    OR --> App
```

> Assim como no bloco 1, o desenho cresce a cada bloco. Aqui aparecem duas
> coisas novas: a função local sendo executada pelo **app** e o segundo
> request enviando o resultado de volta ao modelo.

---

## Por que tools?

No bloco 1 o modelo só sabia gerar texto: ele não acessa a internet, não lê
arquivos, não consulta um banco, não faz contas com precisão. As **tools** são
a forma de dar capacidades ao modelo sem ensiná-lo a executar nada: nós
descrevemos funções que o **nosso app** sabe executar, e o modelo pode pedir
para chamá-las.

Ponto central: **o modelo nunca executa nada**. Ele apenas responde dizendo
"quero chamar a função X com os argumentos Y". Quem executa é o nosso código.

---

## Como funciona

### 1. Descrevemos as ferramentas no request

Junto com `model` e `messages`, enviamos o campo **`tools`** — uma lista de
ferramentas disponíveis, no formato de função:

```json
{
  "model": "nvidia/nemotron-3.5-lightning:free",
  "messages": [
    { "role": "user", "content": "Como está o tempo em Aparecida de Goiânia?" }
  ],
  "tools": [
    {
      "type": "function",
      "function": {
        "name": "buscar_clima",
        "description": "Busca o clima atual de uma cidade",
        "parameters": {
          "type": "object",
          "properties": {
            "cidade": { "type": "string", "description": "Nome da cidade" }
          },
          "required": ["cidade"]
        }
      }
    }
  ]
}
```

- **`type`** — `function`.
- **`function.name`** — nome da função (ex.: `buscar_clima`).
- **`function.description`** — o que ela faz. É o que o modelo lê para decidir
  *quando* chamá-la.
- **`function.parameters`** — JSON Schema dos argumentos que a função aceita
  (tipos, obrigatórios, etc.).

Opcionalmente, **`tool_choice`** controla se o modelo é obrigado a chamar uma
tool, se pode escolher ou se não pode usar nenhuma.

### 2. O modelo responde com um pedido de tool call

A resposta continua sendo um JSON de chat completion, mas a mensagem de
`choices[0].message` pode vir sem `content` e com **`tool_calls`**:

```json
{
  "id": "gen-...",
  "model": "nvidia/nemotron-3.5-lightning:free",
  "choices": [
    {
      "index": 0,
      "message": {
        "role": "assistant",
        "content": null,
        "tool_calls": [
          {
            "id": "call_abc123",
            "type": "function",
            "function": {
              "name": "buscar_clima",
              "arguments": "{\"cidade\":\"Aparecida de Goiânia\"}"
            }
          }
        ]
      },
      "finish_reason": "tool_calls"
    }
  ],
  "usage": { "prompt_tokens": 50, "completion_tokens": 20, "total_tokens": 70 }
}
```

- **`id`** — identificador desse pedido de chamada; vamos precisar dele depois.
- **`type`** — `function`.
- **`function.name`** — qual ferramenta o modelo quer chamar.
- **`function.arguments`** — os argumentos em JSON, gerados pelo modelo.
- **`finish_reason`** — nesse caso costuma ser `tool_calls`.

Esse pedido **não é uma resposta ao usuário**; é o modelo pedindo ajuda.

### 3. O app executa a ferramenta localmente

O nosso código lê `tool_calls[0].function.name`, encontra a função
correspondente no app, converte `arguments` de JSON para os parâmetros da
função, executa e obtém um resultado:

```json
{
  "cidade": "Aparecida de Goiânia",
  "temperatura_c": 28,
  "condicao": "ensolarado"
}
```

Esse JSON é só o retorno da nossa função — o modelo ainda não viu nada disso.

### 4. O resultado volta para o contexto e o modelo responde

O app anexa ao contexto:

1. a mensagem anterior do `assistant` com o(s) `tool_calls` (para o modelo
   lembrar do que pediu);
2. uma nova mensagem com **`role: "tool"`**, contendo `tool_call_id` (o mesmo
   `id` do pedido) e `content` (o resultado da função, em texto/JSON):

```json
{
  "model": "nvidia/nemotron-3.5-lightning:free",
  "messages": [
    { "role": "system", "content": "..." },
    { "role": "user", "content": "..." },
    { "role": "assistant", "content": null, "tool_calls": [ { "...": "..." } ] },
    {
      "role": "tool",
      "tool_call_id": "call_abc123",
      "content": "{\"cidade\":\"Aparecida de Goiânia\",\"temperatura_c\":28,\"condicao\":\"ensolarado\"}"
    }
  ],
  "tools": [ { "...": "..." } ]
}
```

Os `...` são as partes que já explicamos acima (system, a pergunta do usuário,
o pedido de tool call e a definição das tools). A mensagem nova é a última,
com `role: "tool"`, anexada no fim do contexto.

E faz um novo `POST` com o contexto inteiro + `tools`. Agora o modelo enxerga
o resultado e gera a resposta final em `content`:

```json
{
  "id": "gen-...",
  "model": "nvidia/nemotron-3.5-lightning:free",
  "choices": [
    {
      "index": 0,
      "message": {
        "role": "assistant",
        "content": "Em Aparecida de Goiânia está ensolarado, com 28°C."
      },
      "finish_reason": "stop"
    }
  ],
  "usage": { "prompt_tokens": 90, "completion_tokens": 15, "total_tokens": 105 }
}
```

Agora sim `content` tem texto e `finish_reason` é `stop`.

Esse ciclo — **modelo pede tool → app executa → resultado volta → modelo
responde** — pode se repetir várias vezes e é o mesmo padrão de "loop" que no
bloco 1 era só texto.

---

## O que muda em relação ao 1_chat

- O request ganha o campo **`tools`** (e opcionalmente `tool_choice`).
- A response pode trazer **`tool_calls`** em vez de texto.
- O contexto ganha dois novos tipos de mensagem: o `assistant` com
  `tool_calls` e a mensagem `role: "tool"` com o resultado.
- O app precisa ter funções locais e um mapa nome → função.

---

## Código

A implementação deste bloco está em [`tool.rb`](./tool.rb) e usa apenas a
biblioteca padrão do Ruby (`net/http`, `json` e `uri`).

O que o arquivo faz:

- Mantém o array `MESSAGES` como contexto da conversa (começando com a
  mensagem `system`).
- Define em `TOOLS` a descrição da função `buscar_clima` (`type`, `name`,
  `description` e `parameters`).
- Define a função local `buscar_clima`, que devolve um JSON mock — executada
  pelo app, nunca pelo modelo.
- `chamar_modelo` faz o `POST` para `/chat/completions` enviando `model`,
  `messages` e `tools`.
- No loop: se a resposta tem `tool_calls`, imprime `[tool] buscar_clima(...)`,
  anexa o pedido do `assistant` ao contexto, executa a função, anexa a
  mensagem `role: "tool"` com `tool_call_id` e o resultado, e chama o modelo
  novamente; quando vem texto em `content`, imprime e encerra o turno.

Para rodar:

```bash
export OPENROUTER_API_KEY="sk-or-v1-xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx"
ruby 2_tools/tool.rb
```

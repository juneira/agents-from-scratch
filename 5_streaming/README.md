# 5_streaming — Agente do zero: streaming de resposta

Este bloco é a **continuação** do [`4_loop`](../4_loop/README.md). Até aqui o
app fazia o `POST` e esperava a resposta inteira chegar para só então exibir.
Agora vamos ver como receber a resposta **aos poucos**, token a token.

---

## Arquitetura

```mermaid
flowchart TD
    App["Nosso app"] -->|"POST com stream: true"| OR["OpenRouter"]
    OR --> LLM["Modelo (LLM)"]
    LLM -->|"gera e envia pedaços"| OR
    OR -->|"text/event-stream <br/> várias linhas data: {...}"| App
    App -->|"lê cada delta.content <br/> e imprime na hora"| Tela["Resposta aparecendo aos poucos"]
    App -->|"ao receber data: [DONE] <br/> anexa o texto completo como assistant"| Ctx["MESSAGES (contexto)"]
```

> Comparado ao `4_loop`, o request ganha `stream: true` e a resposta deixa de
> ser um único JSON: vira um fluxo de eventos SSE com pedaços da resposta.

---

## Por que streaming?

Sem streaming, o app manda o request, o provedor gera a resposta inteira e só
no fim devolve tudo de uma vez — o usuário fica olhando para a tela parada até
a resposta completa. Com streaming, cada pedaço da resposta chega assim que é
gerado, então o texto aparece aos poucos (como no ChatGPT).

Didaticamente, é também a forma mais direta de ver que o modelo gera **token a
token**, não o texto todo de uma vez.

---

## Como funciona

### 1. No request

O corpo continua igual ao dos blocos anteriores (`model`, `messages`, `tools`),
mas ganha:

- **`stream: true`** — pede a resposta em streaming.

### 2. Na resposta: Server-Sent Events (SSE)

A resposta não é um JSON único; é um fluxo `text/event-stream`. Cada pedaço
vem como uma linha começando com `data:` contendo um JSON menor. Entre os
eventos há linhas em branco, e no final vem `data: [DONE]`.

Um evento de texto se parece com:

```json
{
  "id": "gen-...",
  "model": "nvidia/nemotron-3.5-lightning:free",
  "choices": [
    {
      "index": 0,
      "delta": { "content": "Olá" },
      "finish_reason": null
    }
  ]
}
```

A diferença em relação ao response normal:

- **`choices[0].delta`** em vez de `choices[0].message`.
- **`delta.content`** traz só um pedaço do texto (uma palavra, parte de uma
  palavra, espaços...). O texto final é a **soma** de todos os `delta.content`.
- **`delta.reasoning`** pode vir também, se o modelo gerar raciocínio.
- No último evento, `finish_reason` vem preenchido (`stop`) e depois chega
  `data: [DONE]`.
- Alguns eventos podem vir só com `usage` (no final) ou sem `content` — é só
  ignorar os pedaços vazios.

### 3. O que o app faz

- Lê o fluxo pedaço por pedaço (sem esperar o fim).
- Para cada linha `data:`, faz o parse do JSON e pega
  `choices[0].delta.content`.
- **Imprime na hora** o pedaço recebido.
- Vai **acumulando** o texto completo numa string.
- Quando chega `data: [DONE]`, anexa o texto acumulado ao contexto como uma
  mensagem `assistant` — exatamente como antes, mas montada a partir dos
  deltas.

### Streaming com tool_calls

Em streaming, os `tool_calls` também chegam fatiados: o primeiro delta traz
`id` e `function.name`, e os deltas seguintes trazem pedaços de
`function.arguments` que precisam ser concatenados. Por isso parsear tool call
em streaming é mais chato que em modo normal — e é uma boa razão para usar
streaming só quando a resposta é texto para o usuário.

---

## O que muda em relação ao 4_loop

- O request ganha **`stream: true`**.
- A resposta deixa de ser um JSON só e vira **vários eventos SSE**.
- O app lê `delta.content` incrementalmente e soma os pedaços.
- O contexto continua igual: no final, a mensagem `assistant` é anexada com o
  texto completo.
- O tratamento de erro muda: um erro no meio do fluxo chega como evento/linha
  diferente, não como um JSON único de resposta.

---

## Código

A implementação deste bloco está em [`stream.rb`](./stream.rb) e usa apenas a
biblioteca padrão do Ruby (`net/http`, `json` e `uri`).

O que o arquivo faz:

- Mantém `MESSAGES` como contexto da conversa (igual ao `1_chat`).
- Faz o `POST` para `/chat/completions` com `stream: true`.
- Lê a resposta em pedaços com `response.read_body do |chunk|`, mantém um
  buffer para completar linhas que chegam cortadas entre chunks, e para cada
  linha `data:` faz o parse e imprime `choices[0].delta.content` na hora.
- Acumula o texto recebido e, ao final, anexa a mensagem `assistant` completa
  ao contexto.

Para rodar:

```bash
export OPENROUTER_API_KEY="sk-or-v1-xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx"
ruby 5_streaming/stream.rb
```

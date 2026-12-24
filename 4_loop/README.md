# 4_loop — Agente do zero: o loop do agente

Este bloco é a **continuação** do [`3_cache`](../3_cache/README.md). Já temos as
peças: chamada de chat completion (`1_chat`), tools (`2_tools`) e cache do
prefixo (`3_cache`). Agora vamos juntá-las no que realmente transforma o
modelo em um **agente**: o loop de decisão.

---

## Arquitetura

```mermaid
flowchart TD
    A["App adiciona a mensagem do usuário <br/> ao contexto"] --> B["POST /chat/completions <br/> messages + tools"]
    B --> C{"A resposta tem tool_calls?"}
    C -->|"sim"| D["App executa a(s) função(ões) <br/> e anexa role: tool ao contexto"]
    D --> B
    C -->|"não"| E["Resposta final em content <br/> finish_reason: stop"]
    E --> F["App exibe a resposta <br/> e encerra o turno"]
```

> A diferença em relação ao `2_tools`: lá o app fazia **uma** rodada de tool e
> já esperava a resposta final. Aqui o caminho `tool_calls → executa → volta
> para o POST` é um **loop**: o modelo pode pedir quantas ferramentas precisar
> até decidir responder.

---

## Por que um loop?

Nos blocos anteriores o modelo resolvia tudo em um passo: ou respondia texto,
ou pedia uma tool e com o resultado já dava a resposta final.

Só que muitas tarefas precisam de **vários passos encadeados**, decididos um a
um conforme o resultado anterior:

- buscar um dado → com o resultado, buscar outro → calcular → responder;
- consultar uma ferramenta, perceber que o resultado não bastou, consultar
  outra;
- executar uma ação, ver o retorno, decidir se precisa corrigir.

O modelo não consegue planejar e executar tudo de uma vez de forma confiável.
O que funciona é dar a ele a capacidade de **agir, ver o resultado e decidir o
próximo passo** — repetidamente. Esse ciclo é o loop do agente.

---

## O ciclo (pensar → agir → observar)

Cada volta do loop é composta por:

1. **O app envia o contexto** (system + histórico + tools) e o modelo responde.
2. **Ação (`tool_calls`)**: se a resposta tem `tool_calls`, o modelo está
   pedindo ferramenta(s). O app executa, anexa a mensagem `role: "tool"` com o
   resultado (a **observação**) e volta para o passo 1.
3. **Parada**: se a resposta não tem `tool_calls` e traz `content` em texto
   (`finish_reason: "stop"`), o modelo decidiu responder — o loop termina e o
   app exibe a resposta.

O contexto vai acumulando a trajetória inteira: pergunta do usuário, cada
pedido de tool, cada resultado e, por fim, a resposta. Na próxima volta o
modelo enxerga tudo o que já aconteceu.

### Exemplo de contexto depois de duas rodadas de tool

```json
{
  "messages": [
    { "role": "system", "content": "Você é um assistente útil." },
    { "role": "user", "content": "Como está o clima em Aparecida de Goiânia e qual a previsão para amanhã?" },
    { "role": "assistant", "content": null, "tool_calls": [
      { "id": "call_1", "type": "function", "function": { "name": "buscar_clima", "arguments": "{\"cidade\":\"Aparecida de Goiânia\"}" } }
    ] },
    { "role": "tool", "tool_call_id": "call_1", "content": "{\"temperatura_c\":28,\"condicao\":\"ensolarado\"}" },
    { "role": "assistant", "content": null, "tool_calls": [
      { "id": "call_2", "type": "function", "function": { "name": "previsao", "arguments": "{\"cidade\":\"Aparecida de Goiânia\"}" } }
    ] },
    { "role": "tool", "tool_call_id": "call_2", "content": "{\"amanha\":\"chuva\",\"temperatura_c\":24}" },
    { "role": "assistant", "content": "Hoje está ensolarado, 28°C, e amanhã há previsão de chuva, 24°C." }
  ]
}
```

O modelo pediu uma tool (`call_1`), viu o resultado, pediu outra (`call_2`), viu
o resultado e só então respondeu em texto.

---

## Cuidados com o loop

- **Limite de iterações**: se o modelo entrar em loop pedindo tools sem parar,
  é preciso cortar (ex.: máximo de N voltas) — sem isso o agente fica preso.
- **Condição de parada clara**: só encerrar quando não houver `tool_calls`. Se
  a resposta vier vazia ou com `finish_reason` diferente de `stop`, vale
  tratar como fim também.
- **Contexto crescendo**: cada volta adiciona mensagens e o próximo POST fica
  cada vez maior (e mais caro), mas o prefixo estável continua favorecendo o
  cache (`3_cache`).
- **Tools podem falhar**: como o app executa a função, o erro também deve ser
  devolvido ao modelo como resultado — ele decide o que fazer com isso.
- **O modelo pode repetir a mesma tool call**: o limite de iterações é a
  proteção mais simples contra isso.

---

## O que muda em relação ao 3_cache

- O request continua igual (`model`, `messages`, `tools`).
- O app ganha um **loop interno** em volta da chamada, em vez de uma única
  sequência `tool_calls → resposta`.
- Surge a **condição de parada** e o **limite de iterações**.
- O contexto passa a documentar a trajetória completa: ações e observações.

---

## Código

A implementação deste bloco está em [`loop.rb`](./loop.rb) e usa apenas a
biblioteca padrão do Ruby (`net/http`, `json` e `uri`).

O que o arquivo faz:

- Define em `TOOLS` duas ferramentas (`buscar_clima` e `buscar_previsao`) e no
  mapa `FUNCOES` as funções locais correspondentes.
- `chamar_modelo` faz o `POST` para `/chat/completions` com `model`,
  `messages` e `tools` (mesmo request dos blocos anteriores).
- No loop interno: se a resposta tem `tool_calls`, anexa o pedido do
  `assistant` ao contexto, executa cada ferramenta pedida, anexa a mensagem
  `role: "tool"` com o resultado e chama o modelo de novo; se não tem
  `tool_calls`, imprime o `content` e encerra o turno.
- `MAX_ITERACOES` limita quantas rodadas de tool o loop aceita, evitando loop
  infinito.

Para rodar:

```bash
export OPENROUTER_API_KEY="sk-or-v1-xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx"
ruby 4_loop/loop.rb
```

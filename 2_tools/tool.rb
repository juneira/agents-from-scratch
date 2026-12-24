require "net/http"
require "json"
require "uri"

URL = URI("https://openrouter.ai/api/v1/chat/completions")

# O contexto da conversa (igual ao 1_chat).
MESSAGES = [
  { role: "system", content: "Você é um assistente útil." }
]

# Descrição das ferramentas que disponibilizamos para o modelo.
TOOLS = [
  {
    type: "function",
    function: {
      name: "buscar_clima",
      description: "Busca o clima atual de uma cidade",
      parameters: {
        type: "object",
        properties: {
          cidade: { type: "string", description: "Nome da cidade" }
        },
        required: ["cidade"]
      }
    }
  }
]

# A função local de verdade. O modelo NUNCA executa isso — quem executa é o app.
def buscar_clima(cidade)
  {
    cidade: cidade,
    temperatura_c: 28,
    condicao: "ensolarado"
  }.to_json
end

# Faz o POST com o contexto inteiro + as tools e devolve a resposta já parseada.
def chamar_modelo
  http = Net::HTTP.new(URL.host, URL.port)
  http.use_ssl = true

  request = Net::HTTP::Post.new(URL)
  request["Authorization"] = "Bearer #{ENV["OPENROUTER_API_KEY"]}"
  request["Content-Type"] = "application/json"
  request.body = {
    model: "nvidia/nemotron-3.5-lightning:free",
    messages: MESSAGES,
    tools: TOOLS
  }.to_json

  JSON.parse(http.request(request).body)
end

loop do
  print "> "
  MESSAGES << { role: "user", content: gets.chomp }

  # Fica repetindo enquanto o modelo pedir ferramentas.
  loop do
    response = chamar_modelo
    message = response["choices"][0]["message"]

    if message["tool_calls"]
      # O modelo pediu uma tool call. Guardamos o pedido no contexto.
      MESSAGES << {
        role: "assistant",
        content: message["content"],
        tool_calls: message["tool_calls"]
      }

      message["tool_calls"].each do |tool_call|
        name = tool_call["function"]["name"]
        argumentos = JSON.parse(tool_call["function"]["arguments"])

        puts "[tool] #{name}(#{argumentos})"

        resultado = buscar_clima(argumentos["cidade"])

        # Devolvemos o resultado ao contexto como uma mensagem "tool".
        MESSAGES << {
          role: "tool",
          tool_call_id: tool_call["id"],
          content: resultado
        }
      end
    else
      # Sem tool call: agora sim é a resposta final em texto.
      puts message["content"]
      MESSAGES << { role: "assistant", content: message["content"] }
      break
    end
  end
end

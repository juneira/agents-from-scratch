require "net/http"
require "json"
require "uri"

URL = URI("https://openrouter.ai/api/v1/chat/completions")

# Proteção simples contra loop infinito.
MAX_ITERACOES = 5

# O contexto da conversa (igual aos blocos anteriores).
MESSAGES = [
  { role: "system", content: "Você é um assistente útil." }
]

# Ferramentas disponíveis para o modelo.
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
  },
  {
    type: "function",
    function: {
      name: "buscar_previsao",
      description: "Busca a previsão do tempo para amanhã em uma cidade",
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

# Funções locais: quem executa é o app, nunca o modelo.
def buscar_clima(cidade)
  {
    cidade: cidade,
    temperatura_c: 28,
    condicao: "ensolarado"
  }.to_json
end

def buscar_previsao(cidade)
  {
    cidade: cidade,
    amanha: "chuva",
    temperatura_c: 24
  }.to_json
end

# Mapa nome -> função, para despachar o que o modelo pedir.
FUNCOES = {
  "buscar_clima" => method(:buscar_clima),
  "buscar_previsao" => method(:buscar_previsao)
}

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

  iteracoes = 0

  # O loop do agente: pensa -> age -> observa -> repete.
  loop do
    response = chamar_modelo
    message = response["choices"][0]["message"]

    # Sem tool_calls: o modelo decidiu responder. Fim do turno.
    unless message["tool_calls"]
      puts message["content"]
      MESSAGES << { role: "assistant", content: message["content"] }
      break
    end

    # Com tool_calls: guarda o pedido e executa cada ferramenta pedida.
    MESSAGES << {
      role: "assistant",
      content: message["content"],
      tool_calls: message["tool_calls"]
    }

    message["tool_calls"].each do |tool_call|
      name = tool_call["function"]["name"]
      argumentos = JSON.parse(tool_call["function"]["arguments"])

      puts "[tool] #{name}(#{argumentos["cidade"]})"

      resultado = FUNCOES[name].call(argumentos["cidade"])

      MESSAGES << {
        role: "tool",
        tool_call_id: tool_call["id"],
        content: resultado
      }
    end

    iteracoes += 1
    if iteracoes >= MAX_ITERACOES
      puts "[limite de iterações atingido]"
      break
    end
  end
end

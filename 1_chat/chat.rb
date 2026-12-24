require "net/http"
require "json"
require "uri"

URL = URI("https://openrouter.ai/api/v1/chat/completions")

# O contexto da conversa: tudo que o modelo "sabe" é isso que mandamos aqui.
MESSAGES = [
  { role: "system", content: "Você é um assistente útil." }
]

loop do
  print "> "
  input = gets.chomp

  # 1. O que o usuário digitou entra no contexto.
  MESSAGES << { role: "user", content: input }

  # 2. Monta a requisição HTTP (sem SDK, na mão).
  http = Net::HTTP.new(URL.host, URL.port)
  http.use_ssl = true

  request = Net::HTTP::Post.new(URL)
  request["Authorization"] = "Bearer #{ENV["OPENROUTER_API_KEY"]}"
  request["Content-Type"] = "application/json"
  request.body = {
    model: "nvidia/nemotron-3.5-lightning:free",
    messages: MESSAGES
  }.to_json

  # 3. Envia o contexto inteiro e lê a resposta.
  response = JSON.parse(http.request(request).body)
  answer = response["choices"][0]["message"]["content"]

  # 4. Mostra a resposta e anexa ao contexto como "assistant".
  puts answer
  MESSAGES << { role: "assistant", content: answer }
end

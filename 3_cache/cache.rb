require "net/http"
require "json"
require "uri"

URL = URI("https://openrouter.ai/api/v1/chat/completions")

# O contexto da conversa (igual ao 1_chat).
MESSAGES = [
  { role: "system", content: "Você é um assistente útil." }
]

loop do
  print "> "
  MESSAGES << { role: "user", content: gets.chomp }

  # Envia o contexto inteiro: o prefixo (system + histórico antigo) se repete,
  # é nele que o provedor pode aproveitar o cache.
  http = Net::HTTP.new(URL.host, URL.port)
  http.use_ssl = true

  request = Net::HTTP::Post.new(URL)
  request["Authorization"] = "Bearer #{ENV["OPENROUTER_API_KEY"]}"
  request["Content-Type"] = "application/json"
  request.body = {
    model: "nvidia/nemotron-3.5-lightning:free",
    messages: MESSAGES
  }.to_json

  response = JSON.parse(http.request(request).body)
  answer = response["choices"][0]["message"]["content"]

  puts answer

  # Mostra o que o provedor reportou sobre o cache neste turno.
  usage = response["usage"]
  details = usage["prompt_tokens_details"]
  puts "prompt_tokens: #{usage["prompt_tokens"]}"
  puts "cached_tokens: #{details["cached_tokens"]}"
  puts "cache_write_tokens: #{details["cache_write_tokens"]}"

  MESSAGES << { role: "assistant", content: answer }
end

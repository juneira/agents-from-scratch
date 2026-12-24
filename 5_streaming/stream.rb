require "net/http"
require "json"
require "uri"

URL = URI("https://openrouter.ai/api/v1/chat/completions")

# O contexto da conversa (igual aos blocos anteriores).
MESSAGES = [
  { role: "system", content: "Você é um assistente útil." }
]

loop do
  print "> "
  MESSAGES << { role: "user", content: gets.chomp }

  http = Net::HTTP.new(URL.host, URL.port)
  http.use_ssl = true

  request = Net::HTTP::Post.new(URL)
  request["Authorization"] = "Bearer #{ENV["OPENROUTER_API_KEY"]}"
  request["Content-Type"] = "application/json"
  request.body = {
    model: "nvidia/nemotron-3.5-lightning:free",
    messages: MESSAGES,
    stream: true
  }.to_json

  # Vai juntando o texto final conforme os pedaços chegam.
  resposta_completa = ""
  buffer = ""

  # Em streaming, a resposta vem como Server-Sent Events (SSE):
  # várias linhas "data: {...}" e, no fim, "data: [DONE]".
  http.request(request) do |response|
    response.read_body do |chunk|
      buffer << chunk

      # Cada evento termina com "\n". O buffer garante que uma linha
      # cortada entre dois chunks seja processada inteira depois.
      while (quebra = buffer.index("\n"))
        linha = buffer.slice!(0..quebra).strip

        next unless linha.start_with?("data: ")

        data = linha.split("data: ", 2)[1].strip
        next if data == "[DONE]"

        evento = JSON.parse(data)
        delta = evento["choices"][0]["delta"]

        # delta.content é só um pedaço do texto (às vezes vem nil).
        next if delta["content"].nil?

        print delta["content"]
        resposta_completa << delta["content"]
      end
    end
  end

  puts

  # No fim, o contexto recebe a mensagem assistant completa (como antes).
  MESSAGES << { role: "assistant", content: resposta_completa }
end

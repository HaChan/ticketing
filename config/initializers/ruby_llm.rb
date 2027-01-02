RubyLLM.configure do |config|
  config.deepseek_api_key = ENV["DEEPSEEK_API_KEY"]
  config.default_model = "deepseek-flash"
  config.deepseek_protocol = :responses
  config.max_retries = 0
  config.request_timeout = 60
end

# frozen_string_literal: true

require 'net/http'
require 'net/http/post/multipart'
require 'benchmark'

# custom sinatra routes
module UC3UrlUtil
  def self.get_url_body(url)
    uri = URI.parse(url)
    response = Net::HTTP.get_response(uri)
    response.body
  end

  def self.get_presign_url(url)
    uri = URI.parse(url)
    response = Net::HTTP.get_response(uri)
    json = ::JSON.parse(response.body)
    json.fetch('url', '')
  end

  def self.get_url(url, ctype: :json)
    uri = URI.parse(url)
    response = Net::HTTP.get_response(uri)
    data = response.body
    content_type ctype
    data
  rescue StandardError => e
    content_type :json
    { uri: uri, error: e.to_s }.to_json
  end

  def self.get_url_json(url)
    body = get_url(url)
    ::JSON.parse(body)
  rescue StandardError => e
    { uri: url, error: e.to_s }
  end

  # this method may be over-customized for EZID.  Consider refactoring.
  def self.post_url_body(url, body: nil, user: nil, password: nil)
    logger.info("URI: #{url}, body: #{body}, user: #{user}, password: #{'****' if password}")
    uri = URI.parse(url)
    req = Net::HTTP::Post.new(uri)
    if user && password
      req.basic_auth(user, password)
      # token = Base64.strict_encode64("#{user}:#{password}")
      # req['Authorization'] = "Basic #{token}"
    end
    req['Content-Type'] = 'text/plain; charset=UTF-8'
    req['Accept'] = 'text/plain'

    req.body = body

    response = Net::HTTP.start(uri.hostname, uri.port, use_ssl: uri.scheme == 'https') do |http|
      http.request(req)
    end
    response.body
  end

  def self.post_url(url, body: nil, user: nil, password: nil)
    json = post_url_body(url, body: body, user: user, password: password)
    content_type :json
    json
  rescue StandardError => e
    content_type :json
    { uri: uri, error: e.to_s }.to_json
  end

  def self.get_url_timing(url, read_timeout: MONITOR_READ_TIMEOUT, open_timeout: MONITOR_OPEN_TIMEOUT)
    status = {
      message: '',
      error: '',
      code: 0,
      body: {}
    }
    timing = Benchmark.realtime do
      uri = URI.parse(url)
      req = Net::HTTP::Get.new(uri)

      response = Net::HTTP.start(
        uri.hostname, uri.port,
        use_ssl: uri.scheme == 'https',
        read_timeout: read_timeout,
        open_timeout: open_timeout
      ) do |http|
        http.request(req)
      end
      status[:code] = response.code.to_i
      status[:message] = response.message
      begin
        status[:body] = ::JSON.parse(response.body)
      rescue StandardError => e
        status[:error] = e.to_s
      end
    rescue StandardError => e
      status[:error] = e.to_s
    end
    status[:error] = 'Timeout' if status[:code].zero?
    status[:timing] = timing
    status
  end

  def self.post_url_json(url, read_timeout: 120)
    uri = URI.parse(url)
    req = Net::HTTP::Post.new(uri)

    response = Net::HTTP.start(uri.hostname, uri.port, use_ssl: uri.scheme == 'https') do |http|
      http.read_timeout = read_timeout
      http.request(req)
    end
    ::JSON.parse(response.body)
  end

  def self.post_url_message(url, body: nil, user: nil, password: nil, message: '')
    jsonbody = post_url_body(url, body: body, user: user, password: password)
    json = ::JSON.parse(jsonbody)
    json['message'] = message unless message.empty?
    json.to_json
  end

  def self.delete_url_resp(url, body: nil, read_timeout: 180, open_timeout: 20)
    uri = URI.parse(url)
    logger.info("Delete URI: #{url}, body: #{body}")
    req = Net::HTTP::Delete.new(uri)
    req['Content-Type'] = '*/*'
    # req['Accept'] = 'text/plain'
    req.body = body

    Net::HTTP.start(
      uri.hostname, uri.port,
      read_timeout: read_timeout,
      open_timeout: open_timeout,
      use_ssl: uri.scheme == 'https'
    ) do |http|
      http.request(req)
    end
  end

  def self.delete_url_message(url, body: nil, message: '')
    resp = delete_url_resp(url, body: body)
    json = ::JSON.parse(resp.body)
    json['message'] = message unless message.empty?
    json.to_json
  end

  def self.post_url_multipart(url, params)
    logger.info("Multipart POST #{url} with #{params.inspect}")
    uri = URI.parse(url)
    req = Net::HTTP::Post::Multipart.new(uri, params)
    Net::HTTP.start(
      uri.hostname,
      uri.port,
      read_timeout: 300
    ) do |http|
      http.request(req)
    end
  end
end

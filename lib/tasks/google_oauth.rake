require 'googleauth'
require 'googleauth/stores/file_token_store'
require 'webrick'

namespace :google do
  desc "Authorize Google Drive and Sheets OAuth access"
  task authorize: :environment do
    REDIRECT_URI = 'http://localhost:8080'
    SCOPES = [
      'https://www.googleapis.com/auth/drive.file',
      'https://www.googleapis.com/auth/spreadsheets'
    ]

    client_id = ENV['GOOGLE_OAUTH_CLIENT_ID'].presence || Rails.application.credentials.dig(:google_oauth, :client_id)
    client_secret = ENV['GOOGLE_OAUTH_CLIENT_SECRET'].presence || Rails.application.credentials.dig(:google_oauth, :client_secret)

    if client_id.blank? || client_secret.blank?
      abort "❌ Set GOOGLE_OAUTH_CLIENT_ID and GOOGLE_OAUTH_CLIENT_SECRET in .env first."
    end

    # No token store: the refresh token is saved only to .env
    authorizer = Google::Auth::UserAuthorizer.new(
      Google::Auth::ClientId.new(client_id, client_secret),
      SCOPES,
      nil
    )

    user_id = 'default'

    puts "\n🔐 Google Drive OAuth Authorization"
    puts "=" * 60

    url = authorizer.get_authorization_url(base_url: REDIRECT_URI)

    puts "\nOpening browser for authorization..."
    puts "If it doesn't open automatically, visit:\n\n#{url}\n\n"

    system("open '#{url}'") if RUBY_PLATFORM =~ /darwin/
    system("xdg-open '#{url}'") if RUBY_PLATFORM =~ /linux/

    # Start a local server to capture the OAuth callback
    code = nil
    server = WEBrick::HTTPServer.new(
      BindAddress: 'localhost',
      Port: 8080,
      Logger: WEBrick::Log.new(File::NULL),
      AccessLog: []
    )

    server.mount_proc '/' do |req, res|
      code = req.query['code']
      res.body = '<html><body><h1>✅ Authorization successful!</h1><p>You can close this tab and return to the terminal.</p></body></html>'
      res.content_type = 'text/html'
      server.shutdown
    end

    puts "Waiting for authorization in browser..."
    server.start

    if code.nil?
      puts "❌ No authorization code received."
      exit 1
    end

    credentials = authorizer.get_credentials_from_code(
      user_id: user_id,
      code: code,
      base_url: REDIRECT_URI
    )

    if credentials.refresh_token.blank?
      abort "❌ Google did not return a refresh token. Run the command again."
    end

    save_to_env_file('GOOGLE_OAUTH_REFRESH_TOKEN', credentials.refresh_token)

    puts "\n✅ Authorization successful!"
    puts "✅ Saved GOOGLE_OAUTH_REFRESH_TOKEN to .env. Restart the server and bin/jobs to load it."
  end

  desc "Setup Google Sheet headers"
  task setup_sheet: :environment do
    require 'google/apis/sheets_v4'

    puts "\n📊 Setting up Google Sheet headers..."

    begin
      service = Google::Apis::SheetsV4::SheetsService.new
      service.authorization = get_google_credentials

      sheet_id = Rails.application.credentials.google_sheet_id

      headers = [
        ['Date', 'Vendor', 'Invoice Number', 'Total Amount', 'Tax Amount', 'Currency', 'Drive Link', 'Processed At']
      ]

      range = 'Sheet1!A1:H1'
      value_range = Google::Apis::SheetsV4::ValueRange.new(values: headers)

      service.update_spreadsheet_value(
        sheet_id,
        range,
        value_range,
        value_input_option: 'RAW'
      )

      puts "✅ Headers added to Google Sheet!"
    rescue => e
      puts "❌ Error: #{e.message}"
      puts "\nMake sure you have run: bin/rails google:authorize"
    end
  end

  desc "Test Google Drive connection"
  task test: :environment do
    require 'google/apis/drive_v3'

    puts "\n🧪 Testing Google Drive connection..."

    begin
      service = Google::Apis::DriveV3::DriveService.new
      service.authorization = get_google_credentials

      result = service.list_files(page_size: 1, fields: 'files(id, name)')

      puts "✅ Connection successful!"
      if result.files.any?
        puts "Sample file found: #{result.files.first.name}"
      end
    rescue => e
      puts "❌ Error: #{e.message}"
      puts "\nRun: bin/rails google:authorize"
    end
  end

  private

  def get_google_credentials
    client_id = Rails.application.credentials.google_oauth[:client_id]
    client_secret = Rails.application.credentials.google_oauth[:client_secret]
    refresh_token = Rails.application.credentials.google_oauth[:refresh_token]

    if refresh_token.nil?
      raise "No refresh token found. Run: bin/rails google:authorize"
    end

    authorizer = Google::Auth::UserAuthorizer.new(
      Google::Auth::ClientId.new(client_id, client_secret),
      [
        'https://www.googleapis.com/auth/drive.file',
        'https://www.googleapis.com/auth/spreadsheets'
      ],
      Google::Auth::Stores::FileTokenStore.new(file: Rails.root.join('tmp', 'google_tokens.yaml'))
    )

    authorizer.get_credentials('default')
  end

  # Adds or replaces one KEY=value line, leaving all other lines unchanged
  def save_to_env_file(key, value, path = Rails.root.join('.env'))
    lines = File.exist?(path) ? File.readlines(path) : []
    lines.reject! { |line| line.match?(/\A\s*(export\s+)?#{Regexp.escape(key)}\s*=/) }
    lines[-1] = "#{lines.last.chomp}\n" if lines.any?
    lines << "#{key}=#{value}\n"

    File.write(path, lines.join, perm: 0o600)
    File.chmod(0o600, path)
  end
end

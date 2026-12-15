require "test_helper"
require "mocha/minitest"
require "mini_magick"
require "tempfile"

class InvoiceParserTest < ActiveSupport::TestCase
  RESPONSE_JSON = {
    particulars: "Sample Cafe", date: "2026-01-01", total_amount: 100,
    currency: "INR", invoice_type: "restaurant"
  }.to_json

  test "resizes an oversized image to at most 2000px before sending it" do
    sent = parse_with_image(width: 3000, height: 1500, content_type: "image/png", format: "png")

    assert_equal "image/png", sent[:media_type]
    image = decoded_image(sent[:data])
    assert_equal "PNG", image.type
    assert_equal [ 2000, 1000 ], [ image.width, image.height ]
  end

  test "does not enlarge a small image" do
    sent = parse_with_image(width: 300, height: 200, content_type: "image/png", format: "png")

    image = decoded_image(sent[:data])
    assert_equal [ 300, 200 ], [ image.width, image.height ]
  end

  test "converts HEIC uploads to JPEG" do
    # Generates a real HEIC file with the local ImageMagick (Active Storage detects the type from the bytes).
    skip "ImageMagick has no HEIC support" unless heic_supported?
    sent = parse_with_image(width: 2500, height: 2500, content_type: "image/heic", format: "heic")

    assert_equal "image/jpeg", sent[:media_type]
    image = decoded_image(sent[:data])
    assert_equal "JPEG", image.type
    assert_equal [ 2000, 2000 ], [ image.width, image.height ]
  end

  private

  # Builds an invoice with a generated image, stubs only the Anthropic client,
  # runs the real parser and returns the image source hash sent to the client.
  def parse_with_image(width:, height:, content_type:, format:)
    sent = nil
    messages = mock("messages")
    messages.expects(:create).with { |args| sent = args[:messages][0][:content][0][:source] }
            .returns(stub(content: [ stub(text: RESPONSE_JSON) ]))
    Anthropic::Client.stubs(:new).returns(stub(messages: messages))

    Tempfile.create([ "generated", ".#{format}" ]) do |file|
      MiniMagick.convert { |c| c << "-size" << "#{width}x#{height}" << "xc:white" << file.path }
      invoice = Invoice.new
      invoice.image.attach(io: File.open(file.path), filename: "invoice.#{format}", content_type: content_type)
      invoice.save!(validate: false)
      InvoiceParser.new(invoice).parse
    end
    sent
  end

  def heic_supported?
    MiniMagick.convert { |c| c << "-list" << "format" }.match?(/^\s*HEIC\*?\s+HEIC\s+\S*[rw]/i)
  rescue StandardError
    false
  end

  def decoded_image(data)
    Tempfile.create("sent") do |file|
      file.binmode.write(Base64.strict_decode64(data))
      file.flush
      image = MiniMagick::Image.open(file.path)
      Struct.new(:type, :width, :height).new(image.type, image.width, image.height)
    end
  end
end

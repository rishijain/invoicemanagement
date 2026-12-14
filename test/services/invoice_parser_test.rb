require "test_helper"
require "mocha/minitest"

# Runs the real image processing (needs ImageMagick); only the Anthropic client is stubbed.
class InvoiceParserTest < ActiveSupport::TestCase
  test "sends a PNG invoice as a decodable PNG" do
    invoice = create_invoice(file_fixture("test_invoice.png"), content_type: "image/png")

    source = sent_image_source(invoice)

    assert_equal "image/png", source[:media_type]
    assert_equal "PNG", decode(source).type
  end

  test "converts a HEIC attachment to JPEG" do
    # PNG bytes labelled as HEIC: this covers the HEIC branch, not HEIC decoding
    invoice = create_invoice(file_fixture("test_invoice.png"), content_type: "image/heic")
    assert_equal "image/heic", invoice.image.content_type

    source = sent_image_source(invoice)

    assert_equal "image/jpeg", source[:media_type]
    assert_equal "\xFF\xD8\xFF".b, Base64.strict_decode64(source[:data]).byteslice(0, 3)
  end

  test "shrinks an image larger than 2000 pixels on a side" do
    Tempfile.create([ "large", ".png" ]) do |file|
      MiniMagick.convert do |convert|
        convert.size "2400x3000"
        convert << "xc:white"
        convert << file.path
      end
      invoice = create_invoice(file.path, content_type: "image/png")

      image = decode(sent_image_source(invoice))

      assert_equal [ 1600, 2000 ], image.dimensions
    end
  end

  private
    def create_invoice(path, content_type:)
      extension = content_type.split("/").last

      File.open(path, "rb") do |io|
        # identify: false stops Active Storage replacing the content type from the bytes
        Invoice.create!(image: { io: io, filename: "invoice.#{extension}", content_type: content_type, identify: false })
      end
    end

    # Parses the invoice with a stubbed client and returns the image source it was sent
    def sent_image_source(invoice)
      request = nil
      response = stub(content: [ stub(text: '{ "particulars": "Test Vendor" }') ])
      messages = mock
      messages.expects(:create).with { |**params| request = params }.returns(response)
      Anthropic::Client.stubs(:new).returns(stub(messages: messages))

      InvoiceParser.new(invoice).parse

      request.dig(:messages, 0, :content, 0, :source)
    end

    def decode(source)
      MiniMagick::Image.read(Base64.strict_decode64(source[:data]))
    end
end

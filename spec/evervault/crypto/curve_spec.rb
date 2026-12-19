# frozen_string_literal: true

require 'openssl'
require 'base64'

# Decrypts the SDK's output with OpenSSL alone, to check each curve end to end. The KDF input is the ephemeral key
# encoded with explicit curve parameters, which this spec takes from OpenSSL, not from the SDK's curve constants.
RSpec.describe Evervault::Crypto::Client do
  let(:config) { Evervault::Config.new(app_id: 'app_test', api_key: 'testing') }
  let(:request) { Evervault::Http::Request.new(config: config) }
  let(:intercept) { Evervault::Http::RequestIntercept.new(request: request, config: config) }
  let(:request_handler) { Evervault::Http::RequestHandler.new(request: request, config: config, cert: intercept) }

  key_fields = { 'secp256k1' => 'ecdhKey', 'prime256v1' => 'ecdhP256Key', 'secp384r1' => 'ecdhP384Key' }
  app_keys = key_fields.keys.to_h { |curve| [curve, OpenSSL::PKey::EC.generate(curve)] }

  def compressed(key)
    Base64.strict_encode64(key.public_key.to_octet_string(:compressed))
  end

  def stub_keys(body)
    stub_request(:get, 'https://api.evervault.com/cages/key').to_return_json(body: body)
  end

  def explicit_spki(curve, point)
    group = OpenSSL::PKey::EC::Group.new(curve)
    group.asn1_flag = OpenSSL::PKey::EC::EXPLICIT_CURVE
    algorithm = OpenSSL::ASN1::Sequence.new([OpenSSL::ASN1::ObjectId.new('1.2.840.10045.2.1'),
                                             OpenSSL::ASN1.decode(group.to_der)])
    OpenSSL::ASN1::Sequence.new([algorithm,
                                 OpenSSL::ASN1::BitString.new(point.to_octet_string(:uncompressed))]).to_der
  end

  def derive_aes_key(curve, app_key, ephemeral_bytes)
    ephemeral_point = OpenSSL::PKey::EC::Point.new(OpenSSL::PKey::EC::Group.new(curve), ephemeral_bytes)
    shared_secret = app_key.dh_compute_key(ephemeral_point)
    kdf_input = shared_secret + [0, 0, 0, 1].pack('C*') + explicit_spki(curve, ephemeral_point)
    OpenSSL::Digest.new('SHA256').digest(kdf_input)
  end

  # Decrypts a string value: datatype 0 in the high bits of the first AAD byte.
  def decrypt(encrypted, curve, app_key)
    version, iv, ephemeral, payload = encrypted.delete_suffix(':$').split(':').values_at(1, -3, -2, -1)
    expect(version).to eq(Evervault::EV_VERSION[curve])
    ephemeral_bytes = Base64.decode64(ephemeral)
    ciphertext = Base64.decode64(payload)

    decipher = OpenSSL::Cipher.new('aes-256-gcm').decrypt
    decipher.key = derive_aes_key(curve, app_key, ephemeral_bytes)
    decipher.iv = Base64.decode64(iv)
    decipher.auth_tag = ciphertext[-16..]
    decipher.auth_data = [Evervault::Crypto::Client::AAD_VERSION_NUMBERS.fetch(version)].pack('C') +
                         ephemeral_bytes + app_key.public_key.to_octet_string(:compressed)
    plaintext = decipher.update(ciphertext[0...-16]) + decipher.final
    plaintext[(2 + plaintext.unpack1('v'))..]
  end

  before do
    mock_valid_cert
    stub_keys(key_fields.to_h { |curve, field| [field, compressed(app_keys[curve])] })
  end

  it 'encrypts with secp384r1 by default' do
    client = described_class.new(request_handler: request_handler, config: config)
    expect(decrypt(client.encrypt('Big Secret'), 'secp384r1', app_keys['secp384r1'])).to eq('Big Secret')
  end

  key_fields.each_key do |curve|
    it "encrypts with #{curve} when config.curve is #{curve}" do
      config.curve = curve
      client = described_class.new(request_handler: request_handler, config: config)
      expect(decrypt(client.encrypt('Big Secret'), curve, app_keys[curve])).to eq('Big Secret')
    end
  end

  it 'fails when the app has no key for the curve' do
    stub_keys('ecdhKey' => compressed(app_keys['secp256k1']), 'ecdhP256Key' => compressed(app_keys['prime256v1']))
    expect { described_class.new(request_handler: request_handler, config: config) }
      .to raise_error(Evervault::Errors::EvervaultError, /do not include a secp384r1 key/)
  end

  it 'rejects an unsupported curve' do
    config.curve = 'secp521r1'
    expect { described_class.new(request_handler: request_handler, config: config) }
      .to raise_error(Evervault::Errors::EvervaultError, /must be one of/)
  end
end

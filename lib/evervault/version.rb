# frozen_string_literal: true

module Evervault
  VERSION = "4.0.0"
  # TODO(P-384): 'TODOP384' is a placeholder. The backend has not defined the P-384 ciphertext format yet. Replace
  # it, and its number in Crypto::Client::AAD_VERSION_NUMBERS, with the values the backend uses before this ships.
  EV_VERSION = { 'prime256v1' => 'QkTC', 'secp256k1' => 'S0lS', 'secp384r1' => 'TODOP384' }.freeze
end

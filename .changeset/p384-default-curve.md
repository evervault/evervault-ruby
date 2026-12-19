---
"evervault-ruby": major
---

Encrypt with P-384 (`secp384r1`) by default. Before, the default curve was `prime256v1`. Values encrypted with P-384 have a different version segment, and their ephemeral key is 22 characters longer (66 base64 characters, not 44). To keep the earlier output, set the curve: `client.configure { |config| config.curve = 'prime256v1' }`. Values that you encrypted before still decrypt. The client now raises `Evervault::Errors::EvervaultError` for an unsupported curve, and when the app's keys do not include a key for the curve.

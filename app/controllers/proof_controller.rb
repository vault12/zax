# Copyright (c) 2015 Vault12, Inc.
# MIT License https://opensource.org/licenses/MIT

class ProofController < ApplicationController
  PROVE_CIPHER_B64 = 256
  attr_reader :body

  before_action :check_global_handshake_limit

  # POST /prove - prove client ownership of a secret key for HPK
  def prove_hpk
    reportCommonErrors("prove_hpk error") do
      # We expect 4 lines, base64 each:
      # 1: h₂(client_token): client_token used to receive a relay session pk
      # 2: a_temp_pk : client temp session key
      # 3: nonce_outter: timestamped nonce
      # 4: crypto_box(JSON, nonce_inner, relay_session_pk, client_temp_sk): Outer crypto-text

      @body = request.body.read PROVE_BODY
      l1, l2, l3, l4 = _check_body_lines @body, 4, 'prove hpk'

      # check and decrypt h2(client_token)
      @h2_ct = _check_client_token l1

      # load @client_token, @relay_token, @session_key from redis
      check_session_state

      # client_temp_pk
      @client_temp_pk = l2.from_b64

      # check that nonce timestamp is within range
      nonce_outer = _check_nonce l3.from_b64

      # decode outter cyphertext
      ctext = l4.from_b64

      # decypher it
      outer_box = RbNaCl::Box.new(@client_temp_pk, @session_key)
      inner = begin
        JSON.parse outer_box.decrypt(nonce_outer, ctext)
      rescue JSON::ParserError
        # Non-JSON plaintext inside a validly encrypted box is a malformed
        # packet (400), not relay trouble: uncaught, ParserError becomes a
        # 500 plus a client-triggerable Sentry event.
        fail BodyError.new self, msg: 'prove_hpk: inner packet is not valid JSON'
      end

      # The decrypted inner packet's structure must be a JSON object with base64 String fields 
      unless inner.is_a?(Hash) and %w(nonce pub_key ctext).all? { |k| inner[k].is_a?(String) }
        fail BodyError.new self, msg: 'prove_hpk: malformed inner packet'
      end

      # Read only the three known fields. Any other key is the client's, and
      # one that is not valid UTF-8 cannot become a Symbol (EncodingError, a 500).
      inner = %w(nonce pub_key ctext).to_h { |k| [k.to_sym, inner[k].from_b64] }

      # check inner nonce timestamp
      _check_nonce inner[:nonce]

      # inner[:pub_key] is the key that is supposed to hash into hpk
      # dechypher inner ctext
      inner_box = RbNaCl::Box.new(inner[:pub_key], @session_key)
      sign = inner_box.decrypt(inner[:nonce], inner[:ctext])

      # construct the hash that depends on the session
      # token pair and on the temp key client sent
      proof_sign = h2(@client_temp_pk + @relay_token + @client_token)

      fail HpkError.new(self, msg:'HPK prove: Signature mismatch') unless sign &&
        proof_sign && proof_sign.length == TOKEN_LEN && sign.eql?(proof_sign)

      # Set HPK to the hash of idenitity key we just decrypted with
      @hpk = h2(inner[:pub_key])

      # --- No exceptions so far - now it is the proof success path ---
      save_hpk_session
      delete_handshake_keys
      mailbox = Mailbox.new @hpk.to_b64
      render plain: "#{mailbox.count}", status: :ok
    end
  end

  # === Private helper functions ===
  private

  # For the ownership verification process we need a pre-established
  # client_token, relay_token and session_key
  def check_session_state
    handshake = Rails.cache.read("handshake_#{@h2_ct}")
    @client_token = handshake.is_a?(Hash) ? handshake[:client_token] : nil
    @relay_token  = handshake.is_a?(Hash) ? handshake[:relay_token] : nil
    @session_key = Rails.cache.read("session_key_#{@h2_ct}")

    # raise an error if in a bad session state
    if @session_key.nil? || @session_key.to_bytes.length != KEY_LEN ||
       @relay_token.nil? || @relay_token.length != TOKEN_LEN ||
       @client_token.nil? || @client_token.length != TOKEN_LEN
      fail SessionKeyError.new self,
        session_key: @session_key ? @session_key.to_bytes[0..3] : nil,
        relay_token: @relay_token ? @relay_token[0..3] : nil,
        client_token: @client_token ? @client_token[0..3] : nil
    end
  end

  # Verify the exact body structure we expect for this call
  def _check_body(body)
    lines = super body
    unless lines && lines.count == 4 &&
           lines[0].length == TOKEN_B64 &&
           lines[1].length == KEY_B64 &&
           lines[2].length == NONCE_B64 &&
           lines[3].length == PROVE_CIPHER_B64
      fail BodyError.new self, msg: "_prove_hpk: malformed body - #{lines ? lines.count : 0} lines"
    end
    lines
  end

  # decocde the client line from base64, then de-mask by applying a specific pad
  def unmask_line(line, mask)
    xor_str line.from_b64, mask
  end

  # Once hpk ownership is proven, increase client/relay key storage
  # timeouts to match the full session duration.
  def save_hpk_session
    # Increase timeouts and save session data on HPK key
    tmout = Rails.configuration.x.relay.session_timeout
    Rails.cache.write("session_key_#{@hpk}", @session_key, expires_in: tmout)
    Rails.cache.write("client_key_#{@hpk}", @client_temp_pk, expires_in: tmout)
    logger.info "#{INFO_GOOD} Saved client and session key for hpk #{MAGENTA}#{dumpHex @hpk}#{ENDCLR}"
  end

  # Delete handshake tokens. We delete the session key as well since it is now
  # stored on the hpk tag.
  def delete_handshake_keys
    Rails.cache.delete("handshake_#{@h2_ct}")
    Rails.cache.delete("session_key_#{@h2_ct}")
  end
end

# Copyright (c) 2026 Vault12, Inc.
# MIT License https://opensource.org/licenses/MIT
require 'test_helper'

# Client strings used to be checked by type only. A string that is not valid
# UTF-8 parsed fine, was stored, and raised JSON::GeneratorError in to_json
# when the mailbox was rendered: a 500 on the recipient's download, which one
# message to a known hpk could pin on that mailbox for its whole lifetime.
class CommandControllerUtf8Test < ActionDispatch::IntegrationTest

  # _client_encrypt_data goes through to_json, which itself refuses invalid
  # UTF-8, so a malformed packet is encrypted from raw text.
  def _post_raw(hpk, plain, *extra_lines)
    n = _make_nonce
    box = RbNaCl::Box.new(@client_key, @session_key)
    _post '/command', hpk, n, box.encrypt(n, plain), *extra_lines
  end

  def _new_hpk
    h2(RbNaCl::PrivateKey.generate.public_key)
  end

  def _download(hpk)
    _setup_keys hpk
    n = _make_nonce
    _post '/command', hpk, n, _client_encrypt_data(n, { cmd: 'download' })
    decrypt_2_lines _check_response _success_response
  end

  test 'a command packet with a string that is not valid UTF-8 is rejected' do
    hpk = _new_hpk
    _setup_keys hpk
    to = _new_hpk

    # raw bytes in a value: lone 0xFF, CESU-8 surrogate, truncated sequence,
    # overlong slash, UTF-16 BOM, and one byte on its own
    ["AAA\xFFBBB", "AAA\xED\xA0\x80BBB", "AAA\xC3BBB", "AAA\xC0\xAFBBB", "AAA\xFE\xFFBBB", "\xFF"].each do |bytes|
      _post_raw hpk, %Q({"cmd":"upload","to":"#{to.to_b64}","payload":"#{bytes}"}).b
      _fail_response :bad_request
    end
    # raw bytes in a key
    _post_raw hpk, %Q({"cmd":"upload","to":"#{to.to_b64}","payload":"x","AA\xFF":1}).b
    _fail_response :bad_request

    # \uXXXX escapes: the parser refuses a lone high surrogate, but turns a
    # lone low surrogate into invalid UTF-8, in a value or in a key
    _post_raw hpk, %Q({"cmd":"upload","to":"#{to.to_b64}","payload":"AAA\\ud800BBB"})
    _fail_response :bad_request
    _post_raw hpk, %Q({"cmd":"upload","to":"#{to.to_b64}","payload":"AAA\\udc00BBB"})
    _fail_response :bad_request
    _post_raw hpk, %Q({"cmd":"upload","to":"#{to.to_b64}","payload":"x","\\udc00":1})
    _fail_response :bad_request

    # the target mailbox got nothing and still answers
    assert_equal [], _download(to)
  end

  test 'valid multibyte UTF-8 still flows' do
    hpk = _new_hpk
    _setup_keys hpk
    to = _new_hpk

    _post_raw hpk, %Q({"cmd":"upload","to":"#{to.to_b64}","payload":"привет 🔐 мир"})
    assert_equal 32, (b64dec _success_response).length

    msgs = _download(to)
    assert_equal ['привет 🔐 мир'], msgs.map { |m| m[:data] }
  end

  test 'startFileUpload with invalid UTF-8 metadata is rejected before anything is stored' do
    hpk = _new_hpk
    _setup_keys hpk
    to = _new_hpk
    nonce = _make_nonce.to_b64

    ["AAA\xFFBBB", 'AAA\\udc00BBB'].each do |ctext|
      _post_raw hpk, %Q({"cmd":"startFileUpload","to":"#{to.to_b64}","file_size":2048,"metadata":{"ctext":"#{ctext}","nonce":"#{nonce}"}}).b
      _fail_response :bad_request
    end

    assert_equal [], _download(to)
  end
end

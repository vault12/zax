# Copyright (c) 2026 Vault12, Inc.
# MIT License https://opensource.org/licenses/MIT
require 'test_helper'

# The part record in file_info is the relay's word about a chunk: its size
# and nonce. A chunk whose recording fails after the disk write stays on disk
# without a record that describes it, so downloadFileChunk checks the size,
# and a malformed nonce is refused before anything is written.
class CommandControllerFileIntegrityTest < ActionDispatch::IntegrationTest

  def _new_hpk
    h2(RbNaCl::PrivateKey.generate.public_key)
  end

  def _start_upload(hpk, to, file_size)
    start = { cmd: 'startFileUpload', to: to.to_b64, file_size: file_size,
              metadata: { ctext: 'meta', nonce: _make_nonce.to_b64 } }
    n = _make_nonce
    _post '/command', hpk, n, _client_encrypt_data(n, start)
    (decrypt_2_lines _check_response _success_response)[:uploadID]
  end

  def _upload_chunk(hpk, upload_id, part, bytes, nonce: _make_nonce.to_b64)
    up = { cmd: 'uploadFileChunk', uploadID: upload_id, part: part, nonce: nonce, last_chunk: true }
    n = _make_nonce
    _post '/command', hpk, n, _client_encrypt_data(n, up), bytes
  end

  def _download_chunk(hpk, upload_id, part)
    _setup_keys hpk
    n = _make_nonce
    _post '/command', hpk, n, _client_encrypt_data(n, { cmd: 'downloadFileChunk', uploadID: upload_id, part: part })
    _check_response _success_response
  end

  test 'downloadFileChunk does not serve a chunk whose size differs from its record' do
    hpk = _new_hpk
    _setup_keys hpk
    to = _new_hpk
    upload_id = _start_upload hpk, to, 20100
    _upload_chunk hpk, upload_id, 0, rand_bytes(256)
    _success_response

    # 512 bytes land behind the record's back where it says 256
    FileManager.new.save_data upload_id.from_b64, rand_bytes(512), 0

    status = decrypt_2_lines _download_chunk(to, upload_id, 0)
    assert_equal 'NOT_FOUND', status[:status]
  end

  test 'uploadFileChunk refuses a nonce that is not base64 of 24 bytes and the part stays intact' do
    hpk = _new_hpk
    _setup_keys hpk
    to = _new_hpk
    upload_id = _start_upload hpk, to, 512_000
    original = rand_bytes(64)
    _upload_chunk hpk, upload_id, 0, original
    _success_response

    # part 0 again with a much larger chunk behind the nonce: 12 and 44 base64
    # chars, either side of the 32 of a 24-byte nonce, and 32 chars that are
    # not base64
    [rand_bytes(8).to_b64, rand_bytes(32).to_b64, '!' * 32].each do |nonce|
      _upload_chunk hpk, upload_id, 0, rand_bytes(512_000), nonce: nonce
      _fail_response :bad_request
    end

    # the record and the bytes on disk are those of the first upload
    n = _make_nonce
    _post '/command', hpk, n, _client_encrypt_data(n, { cmd: 'fileStatus', uploadID: upload_id })
    status = decrypt_2_lines _check_response _success_response
    assert_equal 'COMPLETE', status[:status]
    assert_equal 64, status[:bytes_stored]
    _payload, file = decrypt_3_lines _download_chunk(to, upload_id, 0)
    assert_equal original, file.from_b64
  end
end

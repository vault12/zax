# Copyright (c) 2015 Vault12, Inc.
# MIT License https://opensource.org/licenses/MIT
require 'test_helper'

class SessionControllerTest < ActionController::TestCase
public

test 'new session token' do
  # fail: no response body
  _raw_post :start_session_token, {}
  _fail_response :bad_request

  # fail: wrong encoding
  post :start_session_token, params: {},
       body: "\xCF:D\x15\xD8\xE3!\xD5{\x17\xF6\xADL$\xD7\xAB\x13\xEC\xF3r\xE4\x8A\xC3\x95v\x02\x9E\xB2\xC4N\xF3h"
  _fail_response :unauthorized

  # fail: 24 instead of 32 bytes
  client_token = rand_bytes 24
  _raw_post :start_session_token, {}, client_token
  _fail_response :unauthorized

  _setup_token
  _raw_post :start_session_token, {}, @client_token
  _success_response
  lines = _check_body response.body
  assert_equal(lines.length, 2) # token and difficulty
  assert_equal(get_diff, lines[1].to_i) # token and difficulty
end

test 'verify session token' do
  # fail test - no body
  _raw_post :verify_session_token, {}
  _fail_response :bad_request

  # fail: wrong encoding
  post :verify_session_token, body: "#{rand_bytes 32}\r\n#{rand_bytes 32}"
  _fail_response :unauthorized

  # fail test - just 1 line
  _raw_post :verify_session_token, {}, rand_bytes(32)
  _fail_response :bad_request

  # fail test - wrong size line 1
  _raw_post :verify_session_token, {},
    rand_bytes(24), rand_bytes(32)
  _fail_response :unauthorized

  # fail test - wrong size line 2
  _raw_post :verify_session_token, {},
    rand_bytes(32), rand_bytes(16)
  _fail_response :bad_request

  # fail test - no such established client_token
  _raw_post :verify_session_token, {},
    rand_bytes(32), rand_bytes(32)
  _fail_response :unauthorized

  # fail test - corrupt base64
  raw_post =
    "#{_corrupt_str(rand_bytes(32).to_b64,false)}\r\n"\
    "#{rand_bytes(32).to_b64}\r\n"
  post :verify_session_token, body: raw_post
  _fail_response :bad_request

  # fail test - random response
  _setup_token
  _raw_post :start_session_token, { }, @client_token
  _raw_post :verify_session_token, {}, h2(@client_token), rand_bytes(32)
  _fail_response :unauthorized

  # Let's do succesful test
  old_diff = get_diff
  set_diff 0

  _setup_token
  _raw_post :start_session_token, {}, @client_token
  _success_response
  body = response.body
  lines = _check_body(body)

  pclient_token = @client_token.to_b64
  @relay_token = lines[0].from_b64
  h2_client_token = h2(@client_token)

  client_relay = @client_token + @relay_token
  h2_client_relay = h2(client_relay)

  p1 = "#{h2_client_token.to_b64}"
  p2 = "#{h2_client_relay.to_b64}"
  plength = p1.length + p2.length
  assert_equal(plength,88)

  _raw_post :verify_session_token, {}, h2_client_token, h2_client_relay
  _success_response
  body = response.body
  lines = _check_body(body)
  sess_key = lines[0].from_b64
  assert_equal Rails.cache.read("session_key_#{h2_client_token}").public_key.to_bytes, sess_key

  set_diff old_diff
end

test 'difficulty' do
  # Setup for diff test
  old_diff = get_diff
  set_diff 0

  _setup_token
  h2_client_token = h2(@client_token)

  # verify_session is single-use, so each attempt needs its own
  # handshake. Re-issue start_session, refresh @relay_token, and return the
  # current 0-difficulty sign h₂(client_token + relay_token).
  fresh_handshake = lambda do
    _raw_post :start_session_token, {}, @client_token
    _success_response
    @relay_token = _check_body(response.body)[0].from_b64
    h2(@client_token + @relay_token)
  end

  h2_client_relay = fresh_handshake.call
  _raw_post :verify_session_token, {}, h2_client_token, h2_client_relay
  _success_response

  # Disable throttling for this test
  save_period = Rails.configuration.x.relay.period
  Rails.configuration.x.relay.period = 0

  # ----- Diff = 1
  set_diff 1
  h2_client_relay = fresh_handshake.call
  _raw_post :verify_session_token, {}, h2_client_token, h2_client_relay
  hash = h2(@client_token + @relay_token + h2_client_relay).bytes
  if (hash[0] % 2) > 0
    _fail_response :unauthorized
  else
    _success_response
  end

  # ----- Diff = 4
  set_diff 4
  h2_client_relay = fresh_handshake.call
  _raw_post :verify_session_token, {}, h2_client_token, h2_client_relay
  bt = h2(@client_token + @relay_token + h2_client_relay).bytes[0]
  unless first_zero_bits? bt, 4
    _fail_response :unauthorized
  else
    _success_response
  end

  h2_client_relay = fresh_handshake.call
  nonce = RbNaCl::Random.random_bytes 32
  until first_zero_bits? h2(@client_token + @relay_token + nonce).bytes[0], 4
    nonce = RbNaCl::Random.random_bytes 32
  end
  _raw_post :verify_session_token, {}, h2_client_token, nonce
  _success_response

  # ----- Diff = 8
  set_diff 8
  h2_client_relay = fresh_handshake.call
  _raw_post :verify_session_token, {}, h2_client_token, h2_client_relay
  unless h2(@client_token + @relay_token + h2_client_relay).bytes[0] == 0
    _fail_response :unauthorized
  else
    _success_response
  end

  h2_client_relay = fresh_handshake.call
  until h2(@client_token + @relay_token + nonce).bytes[0] == 0
    nonce = RbNaCl::Random.random_bytes 32
  end
  _raw_post :verify_session_token, {}, h2_client_token, nonce
  _success_response

  # ----- Diff = 11
  set_diff 11
  h2_client_relay = fresh_handshake.call
  _raw_post :verify_session_token, {}, h2_client_token, h2_client_relay
  _fail_response :unauthorized

  # (failed verify above did not burn the slot — same handshake still valid)
  until array_zero_bits? h2(@client_token + @relay_token + nonce).bytes, 11
    nonce = RbNaCl::Random.random_bytes 32
  end
  _raw_post :verify_session_token, {}, h2_client_token, nonce
  _success_response

  set_diff old_diff

  # restore throttle
  Rails.configuration.x.relay.period = save_period
end

# Dynamic difficulty on at difficulty 0, for the duration of the block. Time
# is frozen so the test and the controller name the same counter, and the
# job election key is taken up front so no request schedules a real
# DiffAdjustJob. Yields the counter key adjust_difficulty increments.
def with_dynamic_difficulty
  save_period = Rails.configuration.x.relay.period
  save_diff = Rails.configuration.x.relay.difficulty
  travel_to Time.utc(1997, 10, 10, 21, 6, 1)
  Rails.configuration.x.relay.period = 15
  Rails.configuration.x.relay.difficulty = 0
  counter = "ZAX_session_counter_#{DateTime.now.minute / 15}"
  $redis.del counter, ZAX_CUR_DIFF, ZAX_TEMP_DIFF
  $redis.set ZAX_DIFF_JOB_UP, 1
  yield counter
ensure
  $redis.del counter, ZAX_DIFF_JOB_UP
  Rails.configuration.x.relay.period = save_period
  Rails.configuration.x.relay.difficulty = save_diff
  travel_back
end

RELAY_FAILURE = 'Something is wrong with this relay. Try again later.'

# Difficulty accounting runs before the action renders. reportCommonErrors
# answers a Redis error with the relay's own 500, and Rails 8 raises
# DoubleRenderError when that second response follows a render.
test 'start_session answers a Redis error in difficulty accounting as a relay error' do
  with_dynamic_difficulty do |counter|
    $redis.set counter, 'not a number' # INCR on it raises Redis::CommandError

    _setup_token
    _raw_post :start_session_token, {}, @client_token
    _fail_response :internal_server_error
    assert_equal RELAY_FAILURE, response.headers['X-Error-Details']
  end
end

test 'verify_session answers a Redis error in difficulty accounting as a relay error' do
  with_dynamic_difficulty do |counter|
    _setup_token
    _raw_post :start_session_token, {}, @client_token
    _success_response
    proof = h2(@client_token + _check_body(response.body)[0].from_b64)

    $redis.set counter, 'not a number'
    _raw_post :verify_session_token, {}, h2(@client_token), proof
    _fail_response :internal_server_error
    assert_equal RELAY_FAILURE, response.headers['X-Error-Details']

    # the failure did not spend the handshake: once Redis answers again the
    # same proof verifies, and it stays single use after that
    $redis.del counter
    _raw_post :verify_session_token, {}, h2(@client_token), proof
    _success_response
    _raw_post :verify_session_token, {}, h2(@client_token), proof
    _fail_response :unauthorized
  end
end

# Failures other than Redis::CommandError reach reportCommonErrors' generic
# rescue (severe_error): the same 500, and the handshake stays unspent too.
test 'verify_session answers a pool timeout in difficulty accounting as a relay error' do
  require 'minitest/mock'
  with_dynamic_difficulty do
    _setup_token
    _raw_post :start_session_token, {}, @client_token
    _success_response
    proof = h2(@client_token + _check_body(response.body)[0].from_b64)

    @controller.stub(:adjust_difficulty, -> { raise ConnectionPool::TimeoutError, 'pool exhausted' }) do
      _raw_post :verify_session_token, {}, h2(@client_token), proof
    end
    _fail_response :internal_server_error
    assert_equal RELAY_FAILURE, response.headers['X-Error-Details']

    _raw_post :verify_session_token, {}, h2(@client_token), proof
    _success_response
  end
end

test 'dynamic difficulty counts each successful handshake step once' do
  with_dynamic_difficulty do |counter|
    _setup_token
    _raw_post :start_session_token, {}, @client_token
    _success_response
    relay_token = _check_body(response.body)[0].from_b64
    assert_equal 1, $redis.get(counter).to_i

    # a rejected verify is not counted and leaves the handshake usable
    _raw_post :verify_session_token, {}, h2(@client_token), rand_bytes(32)
    _fail_response :unauthorized
    assert_equal 1, $redis.get(counter).to_i

    _raw_post :verify_session_token, {}, h2(@client_token), h2(@client_token + relay_token)
    _success_response
    assert_equal 2, $redis.get(counter).to_i
  end
end
end

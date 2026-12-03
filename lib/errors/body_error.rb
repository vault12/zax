# Copyright (c) 2015 Vault12, Inc.
# MIT License https://opensource.org/licenses/MIT
require 'errors/zax_error'

module Errors
  class BodyError < ZaxError
    # Inform client about formatting errors, body check
    # is procesed before accessing relay internal state.
    # Given as client_detail so the one head in ZaxError#http_fail carries
    # it: a second head raises DoubleRenderError since Rails 8.0.
    def client_detail
      'Request BODY does not match this request specification'
    end

    def http_fail
      super
      warn "#{INFO_NEG} bad request body\n"\
        "#{@data[:msg]}: '#{@data[:body]}', #{@data[:lines]} line(s)"
    end
  end
end

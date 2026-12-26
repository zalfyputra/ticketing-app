ActiveSupport.on_load(:action_dispatch_request) do
  # Overrides a private Rails method: it logs the raw body, passwords included, and has no setting to filter or disable that.
  private def log_parse_error_once
    @parse_error_logged ||= logger&.debug("Error occurred while parsing request parameters.")
  end
end

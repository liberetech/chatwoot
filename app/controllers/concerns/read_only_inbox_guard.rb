# Libere: inboxes listed in READ_ONLY_INBOX_IDS have moved to Hi!. Dashboard users keep
# reading and searching them but cannot write there; API access tokens (integrations, bots) still can.
module ReadOnlyInboxGuard
  READ_ONLY_INBOX_ERROR = 'Esta bandeja ya está en Hi!: responde desde Hi!.'.freeze

  def self.inbox_ids
    ENV.fetch('READ_ONLY_INBOX_IDS', '').split(',').filter_map { |id| Integer(id.strip, exception: false) }
  end

  private

  def ensure_conversation_inbox_writable!
    ensure_inboxes_writable!(@conversation.inbox_id)
  end

  def ensure_contact_inbox_writable!
    ensure_inboxes_writable!(@contact_inbox.inbox_id)
  end

  def ensure_macro_conversations_writable!
    ensure_inboxes_writable!(Current.account.conversations.where(display_id: Array(params[:conversation_ids])).distinct.pluck(:inbox_id))
  end

  def ensure_inboxes_writable!(inbox_ids)
    return if authenticate_by_access_token?
    return unless Array(inbox_ids).intersect?(ReadOnlyInboxGuard.inbox_ids)

    render json: { error: READ_ONLY_INBOX_ERROR }, status: :unprocessable_entity
  end
end

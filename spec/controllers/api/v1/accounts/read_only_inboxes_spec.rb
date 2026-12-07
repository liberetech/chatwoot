require 'rails_helper'

RSpec.describe 'Read-only inboxes (READ_ONLY_INBOX_IDS)', type: :request do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:other_inbox) { create(:inbox, account: account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:administrator) { create(:user, account: account, role: :administrator) }
  let(:conversation) { create(:conversation, inbox: inbox, account: account) }
  let(:error) { ReadOnlyInboxGuard::READ_ONLY_INBOX_ERROR }

  before do
    create(:inbox_member, inbox: inbox, user: agent)
    create(:inbox_member, inbox: other_inbox, user: agent)
  end

  around do |example|
    with_modified_env(READ_ONLY_INBOX_IDS: "#{inbox.id}, 999999") { example.run }
  end

  def post_message(conv, headers, params = { content: 'hello' })
    post api_v1_account_conversation_messages_url(account_id: account.id, conversation_id: conv.display_id),
         params: params, headers: headers, as: :json
  end

  describe 'POST /api/v1/accounts/{account.id}/conversations/{id}/messages' do
    it 'rejects a reply from the dashboard' do
      post_message(conversation, agent.create_new_auth_token)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['error']).to eq(error)
      expect(conversation.messages.count).to eq(0)
    end

    it 'rejects a private note from the dashboard' do
      post_message(conversation, agent.create_new_auth_token, { content: 'note', private: true })

      expect(response).to have_http_status(:unprocessable_entity)
      expect(conversation.messages.count).to eq(0)
    end

    it 'rejects an administrator too' do
      post_message(conversation, administrator.create_new_auth_token)

      expect(response).to have_http_status(:unprocessable_entity)
    end

    it 'accepts an API access token' do
      post_message(conversation, { api_access_token: agent.access_token.token })

      expect(response).to have_http_status(:success)
      expect(conversation.messages.count).to eq(1)
    end

    it 'accepts other inboxes' do
      other = create(:conversation, inbox: other_inbox, account: account)

      post_message(other, agent.create_new_auth_token)

      expect(response).to have_http_status(:success)
      expect(other.messages.count).to eq(1)
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/conversations/{id}/messages/{id}/retry' do
    it 'rejects a retry from the dashboard' do
      message = create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :outgoing, status: :failed)

      post retry_api_v1_account_conversation_message_url(account_id: account.id, conversation_id: conversation.display_id, id: message.id),
           headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(message.reload.status).to eq('failed')
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/conversations' do
    it 'rejects a new conversation from the dashboard' do
      contact_inbox = create(:contact_inbox, contact: create(:contact, account: account), inbox: inbox)

      expect do
        post "/api/v1/accounts/#{account.id}/conversations",
             params: { source_id: contact_inbox.source_id, message: { content: 'hello' } },
             headers: agent.create_new_auth_token, as: :json
      end.not_to change(Conversation, :count)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['error']).to eq(error)
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/macros/{id}/execute' do
    it 'rejects a macro on a conversation of a read-only inbox' do
      macro = create(:macro, account: account, created_by: administrator, updated_by: administrator,
                             actions: [{ 'action_name' => 'send_message', 'action_params' => ['hello'] }])

      conversation_ids = [conversation.display_id]

      expect do
        post "/api/v1/accounts/#{account.id}/macros/#{macro.id}/execute",
             params: { conversation_ids: conversation_ids },
             headers: administrator.create_new_auth_token
      end.not_to have_enqueued_job(MacrosExecutionJob)

      expect(response).to have_http_status(:unprocessable_entity)
    end
  end
end

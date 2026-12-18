# frozen_string_literal: true

require 'rails_helper'

RSpec.describe NotifyWebhookJob, type: :job do
  subject(:perform!) { described_class.perform_now(notification_id: notification.id) }

  let(:perform_and_ignore_errors!) do
    perform!
  rescue StandardError
    nil
  end
  let(:subscription) { create(:subscription, :no_email_address) }
  let(:notification) { create(:notification, :webhook, subscription:, delivered_at:, delivery_attempted_at: nil) }
  let(:delivered_at) { nil }
  let(:client) { class_double(Faraday, post: nil, headers: client_headers) }
  let(:client_headers) { {} }
  let(:data) { NotificationSerializer.new(notification).serializable_hash.to_json }
  let(:hmac) { Encryptor.hmac(notification.subscription.secret, data) }
  let(:post_headers) { { 'PECS-SIGNATURE': hmac, 'PECS-NOTIFICATION-ID': notification.id } }

  context 'when notification and subscription are active' do
    before { allow(Faraday).to receive(:new).and_return(client) }

    context 'when the notification has already been delivered' do
      # NB: need to be explicit about the time in the test otherwise there can be a few nanoseconds difference in CircleCI tests
      let(:delivered_at) { Time.zone.parse('2020-02-02 02:02:02.00') }

      before { allow(client).to receive(:post) }

      it 'does not notify the webhook' do
        perform!
        expect(client).not_to have_received(:post)
      end

      it 'returns nil' do
        expect(perform!).to be_nil
      end

      it 'does not set delivered_at' do
        expect { perform_and_ignore_errors! }.not_to change { notification.reload.delivered_at }.from(delivered_at)
      end

      it 'does not update delivery_attempted_at' do
        expect { perform_and_ignore_errors! }.not_to change { notification.reload.delivery_attempted_at }.from(nil)
      end

      it 'does not update delivery_attempts' do
        expect { perform_and_ignore_errors! }.not_to change { notification.reload.delivery_attempts }.from(0)
      end

      it 'does not update response_id' do
        expect { perform_and_ignore_errors! }.not_to change { notification.reload.response_id }.from(nil)
      end
    end

    context 'when a response is received from the callback_url' do
      before { allow(client).to receive(:post).and_return(response) }

      describe 'basic authentication' do
        subject(:authorization) { client_headers['Authorization'] }

        let(:response) { instance_double(Faraday::Response, success?: true, status: 202) }

        before { perform! }

        context 'when the subscription has basic authentication enabled' do
          it 'sets the basic authentication header' do
            expect(authorization).to eql("Basic #{Base64.strict_encode64('username:password')}")
          end
        end

        context 'when the subscription does not have basic authentication enabled' do
          let(:subscription) { create(:subscription, :no_email_address, :no_basic_auth) }

          it 'does not set the basic authentication header' do
            expect(authorization).to be_nil
          end
        end
      end

      context 'when the callback response is a success' do
        let(:response) { instance_double(Faraday::Response, success?: true, status: 202) }

        before { perform! }

        it 'posts JSON to the callback_url' do
          expect(client).to have_received(:post).with(notification.subscription.callback_url, data, post_headers)
        end

        it 'updates delivered_at' do
          expect(notification.reload.delivered_at).not_to be_nil
        end
      end

      context 'when the callback response is a failure' do
        let(:response) { instance_double(Faraday::Response, success?: false, status: 503, reason_phrase: 'Server error', body: { message: 'some message', error: 'some error' }.to_json) }

        it 'raises Notification failed error' do
          expect { perform! }.to raise_error(RetryJobError, /Non-success status received/)
        end

        it 'updates delivery_attempts' do
          expect { perform_and_ignore_errors! }.to change { notification.reload.delivery_attempts }.from(0).to(1)
        end

        it 'updates delivery_attempted_at' do
          expect { perform_and_ignore_errors! }.to change { notification.reload.delivery_attempted_at }.from(nil)
        end
      end
    end

    context 'when an error is raised by Faraday' do
      before do
        allow(client).to receive(:post).and_raise(Faraday::ClientError.new('Internet is unplugged'))
      end

      it 'raises Notification failed error' do
        expect { perform! }.to raise_error(RetryJobError, 'Internet is unplugged')
      end

      it 'updates delivery_attempts' do
        expect { perform_and_ignore_errors! }.to change { notification.reload.delivery_attempts }.from(0).to(1)
      end

      it 'updates delivery_attempted_at' do
        expect { perform_and_ignore_errors! }.to change { notification.reload.delivery_attempted_at }.from(nil)
      end
    end
  end

  context 'when delivering a cross-supplier move notification' do
    let(:origin_supplier) { create(:supplier) }
    let(:subscription) { create(:subscription, :no_email_address) }
    let(:from_location) { create(:location, :prison, suppliers: [origin_supplier]) }
    let(:to_location) { create(:location, destination_type, suppliers: [subscription.supplier]) }
    let(:move) { create(:move, from_location:, to_location:, supplier: origin_supplier) }
    let(:notification) { create(:notification, :webhook, subscription:, topic: move, event_type:, delivered_at: nil) }
    let(:response) { instance_double(Faraday::Response, success?: true, status: 202) }

    before do
      allow(Faraday).to receive(:new).and_return(client)
      allow(client).to receive(:post).and_return(response)
    end

    [
      ['an add when the destination is a prison', 'cross_supplier_move_add', :prison],
      ['a removal when the destination is a court', 'cross_supplier_move_remove', :court],
    ].each do |name, type, location_type|
      context "when processing #{name}" do
        let(:event_type) { type }
        let(:destination_type) { location_type }

        it 'delivers the notification' do
          perform!

          expect(notification.reload).not_to be_discarded
          expect(notification.delivered_at).to be_present
          expect(client).to have_received(:post).once
        end
      end
    end
  end

  context 'when notification is discarded' do
    before { notification.discard! }

    it 'raises a Record Not Found error' do
      expect { perform! }.to raise_error(ActiveRecord::RecordNotFound)
    end
  end
end

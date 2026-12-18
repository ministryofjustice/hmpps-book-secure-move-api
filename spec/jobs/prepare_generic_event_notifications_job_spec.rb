# frozen_string_literal: true

require 'rails_helper'

RSpec.describe PrepareGenericEventNotificationsJob, type: :job do
  subject(:perform) do
    described_class.perform_now(
      topic_id: generic_event.id,
      action_name: 'create_event',
      queue_as: :some_queue_name,
      send_webhooks: true,
      send_emails: false,
      only_supplier_id: nil,
    )
  end

  let(:subscription) { create :subscription }
  let(:supplier) { create :supplier, name: 'test', subscriptions: [subscription] }
  let(:location) { create :location, suppliers: [supplier] }
  let(:move) { create :move, from_location: location, supplier: }
  let(:per) { create :person_escort_record, move: }
  let(:generic_event) { create :event_per_generic, eventable: per }

  before do
    create(:notification_type, :webhook)

    allow(NotifyWebhookJob).to receive(:perform_later)
    allow(NotifyEmailJob).to receive(:perform_later)
  end

  context 'when notifying about a generic event' do
    it 'creates a webhook notification record' do
      expect { perform }.to change(Notification.webhooks, :count).by(1)
    end

    it 'does not create an email notification record' do
      expect { perform }.not_to change(Notification.emails, :count)
    end

    it 'schedules NotifyWebhookJob' do
      perform

      expect(NotifyWebhookJob)
        .to have_received(:perform_later)
        .once
        .with(notification_id: Notification.webhooks.last.id, queue_as: :some_queue_name)
    end

    it 'does not schedule a NotifyEmailJob' do
      perform

      expect(NotifyEmailJob).not_to have_received(:perform_later)
    end

    context 'when the destination has a different supplier' do
      let!(:destination_subscription) { create(:subscription) }
      let(:destination_supplier) { destination_subscription.supplier }

      [
        ['court', Location::LOCATION_TYPE_COURT, true],
        ['prison', Location::LOCATION_TYPE_PRISON, false],
      ].each do |name, location_type, notification_sent|
        context "when the destination is a #{name}" do
          let(:to_location) { create(:location, location_type:, suppliers: [destination_supplier]) }
          let(:move) { create(:move, from_location: location, to_location:, supplier:) }

          it 'creates a notification for the destination supplier only when the location is eligible' do
            perform

            expected = [subscription.id]
            expected << destination_subscription.id if notification_sent
            expect(Notification.webhooks.pluck(:subscription_id)).to match_array(expected)
          end
        end
      end
    end
  end
end

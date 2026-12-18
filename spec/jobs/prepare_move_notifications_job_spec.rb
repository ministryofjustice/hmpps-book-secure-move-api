# frozen_string_literal: true

require 'rails_helper'

RSpec.describe PrepareMoveNotificationsJob, type: :job do
  subject(:perform) do
    described_class.perform_now(topic_id: move.id, action_name:, queue_as: :some_queue_name, send_webhooks:, send_emails:, only_supplier_id:)
  end

  let(:subscription) { create :subscription }
  let(:supplier) { create :supplier, name: 'test', subscriptions: [subscription] }
  let(:location) { create :location, suppliers: [supplier] }
  let(:move) { create :move, from_location: location, supplier: }
  let(:action_name) { 'create' }
  let(:send_webhooks) { true }
  let(:send_emails) { true }
  let(:only_supplier_id) { nil }
  let(:envs) { { FEATURE_FLAG_CROSS_SUPPLIER_NOTIFICATIONS_SUPPLIERS: 'geoamey,serco' } }

  before do
    create(:notification_type, :webhook)
    create(:notification_type, :email)

    allow(NotifyWebhookJob).to receive(:perform_later)
    allow(NotifyEmailJob).to receive(:perform_later)
  end

  around do |example|
    ClimateControl.modify(**envs) do
      example.run
    end
  end

  shared_examples_for 'it creates a webhook notification record' do
    it do
      expect { perform }.to change(Notification.webhooks, :count).by(1)
    end
  end

  shared_examples_for 'it does not create a webhook notification record' do
    it do
      expect { perform }.not_to change(Notification.webhooks, :count)
    end
  end

  shared_examples_for 'it creates an email notification record' do
    it do
      expect { perform }.to change(Notification.emails, :count).by(1)
    end
  end

  shared_examples_for 'it does not create an email notification record' do
    it do
      expect { perform }.not_to change(Notification.emails, :count)
    end
  end

  shared_examples_for 'it schedules NotifyWebhookJob' do
    before { perform }

    it { expect(NotifyWebhookJob).to have_received(:perform_later).with(notification_id: Notification.webhooks.last.id, queue_as: :some_queue_name) }
  end

  shared_examples_for 'it does not schedule NotifyWebhookJob' do
    before { perform }

    it { expect(NotifyWebhookJob).not_to have_received(:perform_later) }
  end

  shared_examples_for 'it schedules NotifyEmailJob' do
    before { perform }

    it { expect(NotifyEmailJob).to have_received(:perform_later).with(notification_id: Notification.emails.last.id, queue_as: :some_queue_name) }
  end

  shared_examples_for 'it does not schedule NotifyEmailJob' do
    before { perform }

    it { expect(NotifyEmailJob).not_to have_received(:perform_later) }
  end

  context 'when creating a move' do
    context 'when a subscription has both a webhook and email addresses' do
      it_behaves_like 'it creates a webhook notification record'
      it_behaves_like 'it creates an email notification record'
      it_behaves_like 'it schedules NotifyWebhookJob'
      it_behaves_like 'it schedules NotifyEmailJob'
    end

    context 'when a subscription has no email addresses' do
      let(:subscription) { create :subscription, :no_email_address }

      it_behaves_like 'it creates a webhook notification record'
      it_behaves_like 'it does not create an email notification record'
      it_behaves_like 'it schedules NotifyWebhookJob'
      it_behaves_like 'it does not schedule NotifyEmailJob'
    end

    context 'when a subscription has no webhook' do
      let(:subscription) { create :subscription, :no_callback_url }

      it_behaves_like 'it does not create a webhook notification record'
      it_behaves_like 'it creates an email notification record'
      it_behaves_like 'it schedules NotifyEmailJob'
      it_behaves_like 'it does not schedule NotifyWebhookJob'
    end

    context 'when it is a cross-supplier move' do
      let!(:initial_supplier) { create(:supplier, :serco) }
      let!(:receiving_supplier) { create(:supplier, :geoamey) }
      let!(:subscription) { create(:subscription, :no_email_address, supplier: initial_supplier) }
      let!(:subscription2) { create(:subscription, :no_email_address, supplier: receiving_supplier) }
      let(:to_location) { create :location, :court, suppliers: [receiving_supplier] }
      let(:move) { create :move, from_location: location, to_location:, supplier: }

      it 'sends the create_move and cross_supplier_move_add notifications to the respective suppliers' do
        perform
        expect(Notification.webhooks.order(:created_at).pluck(:subscription_id, :event_type)).to contain_exactly(
          [subscription.id, 'create_move'],
          [subscription2.id, 'cross_supplier_move_add'],
        )
      end

      context 'when the feature flag is not set' do
        let(:envs) { { FEATURE_FLAG_CROSS_SUPPLIER_NOTIFICATIONS_SUPPLIERS: '' } }

        it 'only sends the create_move notification to the initial supplier' do
          perform
          expect(Notification.webhooks.order(:created_at).pluck(:subscription_id, :event_type)).to contain_exactly(
            [subscription.id, 'create_move'],
          )
        end
      end
    end
  end

  context 'when updating a move' do
    let(:action_name) { 'update' }

    context 'when a subscription has both a webhook and email addresses' do
      it_behaves_like 'it creates a webhook notification record'
      it_behaves_like 'it creates an email notification record'
      it_behaves_like 'it schedules NotifyWebhookJob'
      it_behaves_like 'it schedules NotifyEmailJob'
    end

    context 'when a subscription has no email addresses' do
      let(:subscription) { create :subscription, :no_email_address }

      it_behaves_like 'it creates a webhook notification record'
      it_behaves_like 'it does not create an email notification record'
      it_behaves_like 'it schedules NotifyWebhookJob'
      it_behaves_like 'it does not schedule NotifyEmailJob'
    end

    context 'when a subscription has no webhook' do
      let(:subscription) { create :subscription, :no_callback_url }

      it_behaves_like 'it does not create a webhook notification record'
      it_behaves_like 'it creates an email notification record'
      it_behaves_like 'it schedules NotifyEmailJob'
      it_behaves_like 'it does not schedule NotifyWebhookJob'
    end

    context 'when it is updated to become a cross-supplier move' do
      let!(:initial_supplier) { create(:supplier, :serco) }
      let!(:receiving_supplier) { create(:supplier, :geoamey) }
      let!(:subscription) { create(:subscription, :no_email_address, supplier: initial_supplier) }
      let!(:subscription2) { create(:subscription, :no_email_address, supplier: receiving_supplier) }
      let(:to_location) { create :location, :court, suppliers: [receiving_supplier] }
      let(:move) { create :move, from_location: location, to_location:, supplier: }

      it 'sends the update_move and cross_supplier_move_add notifications to the respective suppliers' do
        perform
        expect(Notification.webhooks.order(:created_at).pluck(:subscription_id, :event_type)).to contain_exactly(
          [subscription.id, 'update_move'],
          [subscription2.id, 'cross_supplier_move_add'],
        )
      end

      context 'when the feature flag is not set' do
        let(:envs) { { FEATURE_FLAG_CROSS_SUPPLIER_NOTIFICATIONS_SUPPLIERS: '' } }

        it 'only sends the update_move notification to the initial supplier' do
          perform
          expect(Notification.webhooks.order(:created_at).pluck(:subscription_id, :event_type)).to contain_exactly(
            [subscription.id, 'update_move'],
          )
        end
      end
    end

    context 'when it is a cross-supplier move that has already been notified' do
      let!(:initial_supplier) { create(:supplier, :serco) }
      let!(:receiving_supplier) { create(:supplier, :geoamey) }
      let!(:subscription) { create(:subscription, :no_email_address, supplier: initial_supplier) }
      let!(:subscription2) { create(:subscription, :no_email_address, supplier: receiving_supplier) }
      let(:to_location) { create :location, :court, suppliers: [receiving_supplier] }
      let(:move) { create :move, from_location: location, to_location:, supplier: }
      let!(:existing_notification) { create(:notification, event_type: 'cross_supplier_move_add', topic: move, subscription: subscription2) }

      it 'sends the update_move and cross_supplier_move_update notifications to the suppliers' do
        perform
        expect(
          Notification.webhooks.order(:created_at).where.not(event_type: 'cross_supplier_move_add').pluck(:subscription_id, :event_type),
        ).to contain_exactly(
          [subscription.id, 'update_move'],
          [subscription2.id, 'cross_supplier_move_update'],
        )
      end

      context 'when the feature flag is not set' do
        let(:envs) { { FEATURE_FLAG_CROSS_SUPPLIER_NOTIFICATIONS_SUPPLIERS: '' } }

        it 'only sends the update_move notification to the initial supplier' do
          perform
          expect(
            Notification.webhooks.order(:created_at).where.not(event_type: 'cross_supplier_move_add').pluck(:subscription_id, :event_type),
          ).to contain_exactly(
            [subscription.id, 'update_move'],
          )
        end
      end
    end
  end

  context 'when updating move status' do
    let(:action_name) { 'update_status' }

    it_behaves_like 'it creates a webhook notification record'
    it_behaves_like 'it creates an email notification record'
    it_behaves_like 'it schedules NotifyWebhookJob'
    it_behaves_like 'it schedules NotifyEmailJob'

    context 'when a create_move notification has not already been sent' do
      it 'sends the notification as create_move' do
        perform
        expect(Notification.webhooks.order(:created_at).last.event_type).to eq('create_move')
      end
    end

    context 'when a create_move notification has already been sent' do
      before do
        subscription.notifications.create!(
          notification_type_id: :webhook, topic: move, event_type: 'create_move',
        )
      end

      it 'sends the notification as update_move_status' do
        perform
        expect(Notification.webhooks.order(:created_at).last.event_type).to eq('update_move_status')
      end
    end
  end

  context 'when cancelling a move' do
    let(:action_name) { 'update_status' }

    before { move.cancel!(cancellation_reason: Move::CANCELLATION_REASON_OTHER) }

    it_behaves_like 'it creates a webhook notification record'
    it_behaves_like 'it creates an email notification record'
    it_behaves_like 'it schedules NotifyWebhookJob'
    it_behaves_like 'it schedules NotifyEmailJob'

    context 'when a create_move notification has not already been sent' do
      it 'sends the notification as update_move_status' do
        perform
        expect(Notification.webhooks.order(:created_at).last.event_type).to eq('update_move_status')
      end
    end

    context 'when a create_move notification has already been sent' do
      before do
        subscription.notifications.create!(
          notification_type_id: :webhook, topic: move, event_type: 'create_move',
        )
      end

      it 'sends the notification as update_move_status' do
        perform
        expect(Notification.webhooks.order(:created_at).last.event_type).to eq('update_move_status')
      end
    end
  end

  context 'when explicitly notifying a cross-supplier move' do
    let(:action_name) { 'cross_supplier_add' }
    let!(:initial_supplier) { create(:supplier, :serco) }
    let!(:receiving_supplier) { create(:supplier, :geoamey) }
    let!(:subscription) { create(:subscription, :no_email_address, supplier: initial_supplier) }
    let!(:subscription2) { create(:subscription, :no_email_address, supplier: receiving_supplier) }
    let(:location_type) { Location::LOCATION_TYPE_COURT }
    let(:to_location) { create :location, location_type:, suppliers: [receiving_supplier] }
    let(:move_type) { location_type == Location::LOCATION_TYPE_HOSPITAL ? 'hospital' : nil }
    let(:move) { create :move, from_location: location, to_location:, supplier:, move_type: }

    [
      ['court', Location::LOCATION_TYPE_COURT, true],
      ['prison', Location::LOCATION_TYPE_PRISON, false],
      ['hospital', Location::LOCATION_TYPE_HOSPITAL, false],
    ].each do |name, type, notification_sent|
      context "when the destination is a #{name}" do
        let(:location_type) { type }

        it 'creates an add for the destination supplier only when the location is eligible' do
          perform

          expected = notification_sent ? [[subscription2.id, 'cross_supplier_move_add']] : []
          expect(Notification.webhooks.pluck(:subscription_id, :event_type)).to match_array(expected)
        end
      end
    end

    context 'when the feature flag is not set' do
      let(:envs) { { FEATURE_FLAG_CROSS_SUPPLIER_NOTIFICATIONS_SUPPLIERS: '' } }

      it 'does not notify the receiving supplier' do
        perform
        expect(Notification.webhooks.order(:created_at).pluck(:subscription_id, :event_type)).to be_empty
      end
    end
  end

  context 'when the destination supplier is not involved in a prison transfer' do
    let!(:initial_supplier) { create(:supplier, :geoamey) }
    let!(:receiving_supplier) { create(:supplier, :serco) }
    let!(:subscription) { create(:subscription, supplier: initial_supplier) }
    let!(:subscription2) { create(:subscription, supplier: receiving_supplier) }
    let(:to_location) { create(:location, :prison, suppliers: [receiving_supplier]) }
    let(:move) { create(:move, :prison_transfer, from_location: location, to_location:, supplier:) }

    %w[create update update_status cross_supplier_move_update].each do |action|
      context "with the #{action} action" do
        let(:action_name) { action }

        it 'does not create webhook or email notifications for the destination supplier' do
          perform

          expect(Notification.where(subscription: subscription2)).to be_empty
          expect(Notification.where(subscription: subscription)).not_to be_empty unless action == 'cross_supplier_move_update'
        end
      end
    end
  end

  context 'when a hospital destination has a different supplier' do
    let!(:initial_supplier) { create(:supplier, :geoamey) }
    let!(:receiving_supplier) { create(:supplier, :serco) }
    let!(:subscription) { create(:subscription, supplier: initial_supplier) }
    let!(:subscription2) { create(:subscription, supplier: receiving_supplier) }
    let(:to_location) { create(:location, :hospital, suppliers: [receiving_supplier]) }
    let(:move) { create(:move, :hospital, from_location: location, to_location:, supplier:) }

    it 'creates normal notifications only for the assigned supplier' do
      perform

      expect(Notification.pluck(:subscription_id, :notification_type_id, :event_type)).to contain_exactly(
        [subscription.id, 'webhook', 'create_move'],
        [subscription.id, 'email', 'create_move'],
      )
    end
  end

  context 'when the origin and destination have the same supplier' do
    let(:to_location) { create(:location, :court, suppliers: [supplier]) }
    let(:move) { create(:move, from_location: location, to_location:, supplier:) }

    { 'create' => 'create_move', 'update' => 'update_move' }.each do |action, event_type|
      context "with the #{action} action" do
        let(:action_name) { action }

        it 'creates the usual webhook and email notifications' do
          perform

          expect(Notification.pluck(:subscription_id, :notification_type_id, :event_type)).to contain_exactly(
            [subscription.id, 'webhook', event_type],
            [subscription.id, 'email', event_type],
          )
        end
      end
    end
  end

  context 'when the move has no destination' do
    let(:from_location) { create(:location, :police, suppliers: [supplier]) }
    let(:move) { create(:move, :video_remand, from_location:, supplier:) }

    it 'creates normal notifications for the assigned supplier' do
      perform

      expect(Notification.pluck(:subscription_id, :notification_type_id, :event_type)).to contain_exactly(
        [subscription.id, 'webhook', 'create_move'],
        [subscription.id, 'email', 'create_move'],
      )
    end

    context 'when explicitly adding a cross-supplier move' do
      let(:action_name) { 'cross_supplier_add' }

      it 'does not create a notification' do
        expect { perform }.not_to change(Notification, :count)
      end
    end
  end

  context 'when a move has a previously notified destination supplier' do
    let!(:initial_supplier) { create(:supplier, :serco) }
    let!(:previous_supplier) { create(:supplier, :geoamey) }
    let!(:new_supplier) { create(:supplier, key: 'new_supplier') }
    let!(:subscription) { create(:subscription, :no_email_address, supplier: initial_supplier) }
    let!(:previous_subscription) { create(:subscription, :no_email_address, supplier: previous_supplier) }
    let!(:new_subscription) { create(:subscription, :no_email_address, supplier: new_supplier) }
    let(:envs) { { FEATURE_FLAG_CROSS_SUPPLIER_NOTIFICATIONS_SUPPLIERS: 'geoamey,serco,new_supplier' } }
    let(:to_location) { create(:location, :court, suppliers: [new_supplier]) }
    let(:move) { create(:move, from_location: location, to_location:, supplier:) }

    before do
      create(:notification, :webhook, event_type: 'cross_supplier_move_add', subscription: previous_subscription, topic: move)
    end

    [
      ['removal before add', %w[cross_supplier_remove cross_supplier_add]],
      ['add before removal', %w[cross_supplier_add cross_supplier_remove]],
    ].each do |name, actions|
      it "creates a removal only for the previous supplier with #{name}" do
        actions.each do |action|
          described_class.perform_now(
            topic_id: move.id,
            action_name: action,
            queue_as: :some_queue_name,
            removal_supplier_ids: action == 'cross_supplier_remove' ? [previous_supplier.id] : nil,
          )
        end

        expect(Notification.webhooks.pluck(:subscription_id, :event_type)).to contain_exactly(
          [previous_subscription.id, 'cross_supplier_move_add'],
          [previous_subscription.id, 'cross_supplier_move_remove'],
          [new_subscription.id, 'cross_supplier_move_add'],
        )
      end
    end

    context 'when the destination changes' do
      include ActiveJob::TestHelper

      let(:previous_to_location) { create(:location, :court, suppliers: [previous_supplier]) }
      let(:move) { create(:move, from_location: location, to_location: previous_to_location, supplier:) }

      it 'prepares a removal for the previous supplier and an add for the new supplier' do
        perform_enqueued_jobs(only: described_class) do
          Notifier.with_cross_supplier_notifications(move) { move.update!(to_location:) }
        end

        expect(Notification.webhooks.pluck(:subscription_id, :event_type)).to contain_exactly(
          [previous_subscription.id, 'cross_supplier_move_add'],
          [previous_subscription.id, 'cross_supplier_move_remove'],
          [new_subscription.id, 'cross_supplier_move_add'],
        )
      end

      context 'when the previous destination was a prison' do
        let(:previous_to_location) { create(:location, :prison, suppliers: [previous_supplier]) }
        let(:move) { create(:move, :prison_transfer, from_location: location, to_location: previous_to_location, supplier:) }

        it 'removes a previously notified supplier' do
          perform_enqueued_jobs(only: described_class) do
            Notifier.with_cross_supplier_notifications(move) { move.update!(to_location:, move_type: 'court_appearance') }
          end

          expect(Notification.webhooks.pluck(:subscription_id, :event_type)).to contain_exactly(
            [previous_subscription.id, 'cross_supplier_move_add'],
            [previous_subscription.id, 'cross_supplier_move_remove'],
            [new_subscription.id, 'cross_supplier_move_add'],
          )
        end
      end

      context 'when both courts have the same supplier' do
        let(:to_location) { create(:location, :court, suppliers: [previous_supplier]) }

        it 'does not add or remove the supplier' do
          perform_enqueued_jobs(only: described_class) do
            Notifier.with_cross_supplier_notifications(move) { move.update!(to_location:) }
          end

          expect(Notification.webhooks.pluck(:subscription_id, :event_type))
            .to contain_exactly([previous_subscription.id, 'cross_supplier_move_add'])
        end
      end
    end
  end

  context 'when explicitly removing a cross-supplier move notification' do
    let(:action_name) { 'cross_supplier_remove' }
    let!(:initial_supplier) { create(:supplier, :serco) }
    let!(:receiving_supplier) { create(:supplier, :geoamey) }
    let!(:subscription) { create(:subscription, :no_email_address, supplier: initial_supplier) }
    let!(:subscription2) { create(:subscription, :no_email_address, supplier: receiving_supplier) }
    let(:to_location) { create :location, :court, suppliers: [initial_supplier] }
    let(:move) { create :move, from_location: location, to_location:, supplier: }
    let!(:notification) { create(:notification, :webhook, event_type: 'cross_supplier_move_add', subscription: subscription2, topic: move) }

    it 'sends the cross_supplier_move_remove notification only to the supplier who received the cross_supplier_move_add' do
      perform
      expect(Notification.webhooks.where.not(event_type: 'cross_supplier_move_add').pluck(:subscription_id, :event_type))
        .to contain_exactly([subscription2.id, 'cross_supplier_move_remove'])
    end

    context 'when the destination is a prison' do
      let(:to_location) { create :location, :prison, suppliers: [receiving_supplier] }
      let(:move) { create :move, :prison_transfer, from_location: location, to_location:, supplier: }

      it 'creates a removal for the previously notified supplier' do
        perform
        expect(Notification.webhooks.where.not(event_type: 'cross_supplier_move_add').pluck(:subscription_id, :event_type))
          .to contain_exactly([subscription2.id, 'cross_supplier_move_remove'])
      end
    end

    context 'when a removal has already been created' do
      before do
        create(:notification, :webhook, event_type: 'cross_supplier_move_remove', subscription: subscription2, topic: move)
      end

      it 'does not create another removal' do
        expect { perform }.not_to change(Notification, :count)
      end
    end

    context 'when a removal is prepared while the move is at the receiving supplier court' do
      let(:to_location) { create :location, :court, suppliers: [receiving_supplier] }

      it 'creates a removal followed by a new add' do
        perform
        described_class.perform_now(topic_id: move.id, action_name: 'cross_supplier_add', queue_as: :some_queue_name)

        expect(Notification.webhooks.where(subscription: subscription2).order(:created_at).pluck(:event_type)).to eq(
          %w[cross_supplier_move_add cross_supplier_move_remove cross_supplier_move_add],
        )
      end
    end

    context 'when the feature flag is not set' do
      let(:envs) { { FEATURE_FLAG_CROSS_SUPPLIER_NOTIFICATIONS_SUPPLIERS: '' } }

      it 'does not notify the receiving supplier' do
        perform
        expect(Notification.webhooks.where.not(event_type: 'cross_supplier_move_add').pluck(:subscription_id, :event_type)).to be_empty
      end
    end
  end

  context 'when confirming a person escort record' do
    let(:action_name) { 'confirm_person_escort_record' }

    it_behaves_like 'it creates a webhook notification record'
    it_behaves_like 'it creates an email notification record'
    it_behaves_like 'it schedules NotifyWebhookJob'
    it_behaves_like 'it schedules NotifyEmailJob'
  end

  context 'when creating a back-dated move' do
    let(:move) { create :move, from_location: location, date: 2.days.ago, supplier: }

    it_behaves_like 'it creates a webhook notification record'
    it_behaves_like 'it does not create an email notification record'
    it_behaves_like 'it schedules NotifyWebhookJob'
    it_behaves_like 'it does not schedule NotifyEmailJob'
  end

  context 'when creating a move for today' do
    let(:move) { create :move, from_location: location, date: Time.zone.today, supplier: }

    it_behaves_like 'it creates a webhook notification record'
    it_behaves_like 'it creates an email notification record'
    it_behaves_like 'it schedules NotifyWebhookJob'
    it_behaves_like 'it schedules NotifyEmailJob'
  end

  context 'when creating a forward-dated move' do
    let(:move) { create :move, from_location: location, date: 2.days.from_now, supplier: }

    it_behaves_like 'it creates a webhook notification record'
    it_behaves_like 'it creates an email notification record'
    it_behaves_like 'it schedules NotifyWebhookJob'
    it_behaves_like 'it schedules NotifyEmailJob'
  end

  context 'when creating a proposed move' do
    let(:move) { create :move, :proposed, from_location: location, date_from: Time.zone.today, supplier: }

    it_behaves_like 'it does not create a webhook notification record'
    it_behaves_like 'it does not create an email notification record'
    it_behaves_like 'it does not schedule NotifyWebhookJob'
    it_behaves_like 'it does not schedule NotifyEmailJob'
  end

  context 'when send_webhooks is false' do
    let(:send_webhooks) { false }

    it_behaves_like 'it does not create a webhook notification record'
    it_behaves_like 'it creates an email notification record'
    it_behaves_like 'it does not schedule NotifyWebhookJob'
    it_behaves_like 'it schedules NotifyEmailJob'
  end

  context 'when send_emails is false' do
    let(:send_emails) { false }

    it_behaves_like 'it creates a webhook notification record'
    it_behaves_like 'it does not create an email notification record'
    it_behaves_like 'it schedules NotifyWebhookJob'
    it_behaves_like 'it does not schedule NotifyEmailJob'
  end

  context 'when only_supplier_id matches the move supplier' do
    let(:only_supplier_id) { supplier.id }

    it_behaves_like 'it creates a webhook notification record'
    it_behaves_like 'it creates an email notification record'
    it_behaves_like 'it schedules NotifyWebhookJob'
    it_behaves_like 'it schedules NotifyEmailJob'
  end

  context 'when only_supplier_id does not match the move supplier' do
    let(:only_supplier_id) { create(:supplier).id }

    it_behaves_like 'it does not create a webhook notification record'
    it_behaves_like 'it does not create an email notification record'
    it_behaves_like 'it does not schedule NotifyWebhookJob'
    it_behaves_like 'it does not schedule NotifyEmailJob'
  end

  context 'when move supplier is different from location suppliers' do
    let!(:move_supplier) { create(:supplier, :geoamey) }
    let!(:location_supplier) { create(:supplier, :serco) }
    let!(:move_supplier_subscription) { create(:subscription, :no_email_address, supplier: move_supplier) }
    let(:from_location) { create(:location, suppliers: [location_supplier]) }
    let(:to_location) { create(:location, suppliers: [location_supplier]) }
    let(:move) { create(:move, from_location:, to_location:, supplier: move_supplier) }

    it 'sends create_move notification to the move supplier regardless of location suppliers' do
      perform

      notifications = Notification.webhooks.pluck(:subscription_id, :event_type)

      # The move's assigned supplier should always get create_move, never cross_supplier_move_add
      expect(notifications).to include([move_supplier_subscription.id, 'create_move'])
      expect(notifications).not_to include([move_supplier_subscription.id, 'cross_supplier_move_add'])
    end
  end

  context 'when move supplier is blocked from cross supplier notifications' do
    let!(:move_supplier) { create(:supplier, :geoamey) }
    let!(:move_supplier_subscription) { create(:subscription, :no_email_address, supplier: move_supplier) }
    let(:move) { create(:move, supplier: move_supplier) }
    let(:job) { described_class.new }

    def attempt_cross_supplier_notification
      job.send(:build_and_send_notifications,
               move_supplier_subscription,
               NotificationType::WEBHOOK,
               move,
               'cross_supplier_add',
               :some_queue_name)
    end

    context 'when move supplier is not in feature flag' do
      let(:envs) { { FEATURE_FLAG_CROSS_SUPPLIER_NOTIFICATIONS_SUPPLIERS: 'serco' } }

      it 'prevents move supplier from receiving cross supplier notifications' do
        expect { attempt_cross_supplier_notification }.not_to change(Notification, :count)
      end
    end

    context 'when move supplier is in feature flag' do
      let(:envs) { { FEATURE_FLAG_CROSS_SUPPLIER_NOTIFICATIONS_SUPPLIERS: 'geoamey,serco' } }

      it 'prevents move supplier from receiving cross supplier notifications even when enabled by feature flag' do
        expect { attempt_cross_supplier_notification }.not_to change(Notification, :count)
      end
    end
  end
end

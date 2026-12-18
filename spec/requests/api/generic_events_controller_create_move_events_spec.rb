# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Api::GenericEventsController do
  let(:eventable_type) { 'moves' }
  let(:eventable_id) { create(:move).id }

  it_behaves_like 'a generic event endpoint', 'MoveAccept'
  it_behaves_like 'a generic event endpoint', 'MoveApprove'
  it_behaves_like 'a generic event endpoint', 'MoveCancel'
  it_behaves_like 'a generic event endpoint', 'MoveCollectionByEscort'
  it_behaves_like 'a generic event endpoint', 'MoveComplete'
  it_behaves_like 'a generic event endpoint', 'MoveCrossSupplierDropOff'
  it_behaves_like 'a generic event endpoint', 'MoveCrossSupplierPickUp'
  it_behaves_like 'a generic event endpoint', 'MoveDateChanged'
  it_behaves_like 'a generic event endpoint', 'MoveLockout'
  it_behaves_like 'a generic event endpoint', 'MoveLodgingEnd'
  it_behaves_like 'a generic event endpoint', 'MoveLodgingStart'
  it_behaves_like 'a generic event endpoint', 'MoveNotifyPremisesOfArrivalIn30Mins'
  it_behaves_like 'a generic event endpoint', 'MoveNotifyPremisesOfDropOffEta'
  it_behaves_like 'a generic event endpoint', 'MoveNotifyPremisesOfPickupEta'
  it_behaves_like 'a generic event endpoint', 'MoveNotifyPremisesOfExpectedCollectionTime'
  it_behaves_like 'a generic event endpoint', 'MoveOperationHmcts'
  it_behaves_like 'a generic event endpoint', 'MoveOperationSafeguard'
  it_behaves_like 'a generic event endpoint', 'MoveOperationTornado'
  it_behaves_like 'a generic event endpoint', 'MoveRedirect'
  it_behaves_like 'a generic event endpoint', 'MoveReject'
  it_behaves_like 'a generic event endpoint', 'MoveStart'
  it_behaves_like 'a generic event endpoint', 'PersonMoveAssault'
  it_behaves_like 'a generic event endpoint', 'PersonMoveBookedIntoReceivingEstablishment'
  it_behaves_like 'a generic event endpoint', 'PersonMoveDeathInCustody'
  it_behaves_like 'a generic event endpoint', 'PersonMoveMajorIncidentOther'
  it_behaves_like 'a generic event endpoint', 'PersonMoveMinorIncidentOther'
  it_behaves_like 'a generic event endpoint', 'PersonMovePersonEscaped'
  it_behaves_like 'a generic event endpoint', 'PersonMovePersonEscapedKpi'
  it_behaves_like 'a generic event endpoint', 'PersonMoveReleasedError'
  it_behaves_like 'a generic event endpoint', 'PersonMoveRoadTrafficAccident'
  it_behaves_like 'a generic event endpoint', 'PersonMoveSeriousInjury'
  it_behaves_like 'a generic event endpoint', 'PersonMoveUsedForce'
  it_behaves_like 'a generic event endpoint', 'PersonMoveVehicleBrokeDown'
  it_behaves_like 'a generic event endpoint', 'PersonMoveVehicleSystemsFailed'

  describe 'remapping of MoveNotifyPremisesOfEta to MoveNotifyPremisesOfDropOffEta' do
    let(:headers) do
      {
        'CONTENT_TYPE': ApiController::CONTENT_TYPE,
        'Accept': 'application/vnd.api+json; version=2',
        'Authorization' => 'Bearer spoofed-token',
      }
    end
    let(:data) do
      {
        type: 'events',
        attributes: {
          event_type: 'MoveNotifyPremisesOfEta',
          occurred_at: '2019-06-16T10:20:30+01:00',
          recorded_at: '2019-06-16T10:20:30+01:00',
          details: {
            expected_at: '2019-06-16T10:20:30+01:00',
          },
        },
        relationships: {
          eventable: { data: { type: eventable_type, id: eventable_id } },
        },
      }
    end

    it 'correctly remaps the old event' do
      expect {
        post '/api/events',
             headers:,
             params: { data: },
             as: :json
      }.to change(GenericEvent::MoveNotifyPremisesOfDropOffEta, :count).by(1)
    end
  end

  context 'when a move has been approved' do
    subject(:move) { create(:move, :proposed) }

    let(:original_date) { Time.zone.today }
    let(:headers) do
      {
        'CONTENT_TYPE': ApiController::CONTENT_TYPE,
        'Accept': 'application/vnd.api+json; version=2',
        'Authorization' => 'Bearer spoofed-token',
      }
    end

    before do
      post '/api/events',
           headers:,
           params: { data: {
             type: 'events',
             attributes: {
               event_type: 'MoveApprove',
               occurred_at: '2019-06-16T10:20:30+01:00',
               recorded_at: '2019-06-16T10:20:30+01:00',
               details: {
                 date: original_date.to_s,
               },
             },
             relationships: {
               eventable: { data: { type: 'moves', id: move.id } },
             },
           } },
           as: :json
    end

    it 'is in the requested state' do
      move.reload
      expect(move.status).to eq('requested')
    end

    context "when the move's date has been changed" do
      before do
        move.date = original_date + 1
        move.save!
      end

      context 'when a new event is added' do
        before do
          post '/api/events',
               headers:,
               params: { data: {
                 type: 'events',
                 attributes: {
                   event_type: 'MoveCollectionByEscort',
                   occurred_at: '2019-06-16T10:20:30+01:00',
                   recorded_at: '2019-06-16T10:20:30+01:00',
                   details: {
                     vehicle_type: '2_cell',
                   },
                 },
                 relationships: {
                   eventable: { data: { type: 'moves', id: move.id } },
                 },
               } },
               as: :json
        end

        it 'does not revert to the original date' do
          move.reload
          expect(move.generic_events.count).to eq(2)
          expect(move.date).to eq(original_date + 1)
        end
      end
    end
  end

  context 'when a non-redirect event is added to a cross-supplier prison transfer' do
    let(:initial_supplier) { create(:supplier, :serco) }
    let(:receiving_supplier) { create(:supplier, :geoamey) }
    let(:from_location) { create(:location, :prison, suppliers: [initial_supplier]) }
    let(:to_location) { create(:location, :prison, suppliers: [receiving_supplier]) }
    let(:move) { create(:move, :prison_transfer, from_location:, to_location:) }
    let(:headers) do
      {
        'CONTENT_TYPE': ApiController::CONTENT_TYPE,
        'Accept': 'application/vnd.api+json; version=2',
        'Authorization' => 'Bearer spoofed-token',
      }
    end

    it 'does not request a cross-supplier removal' do
      allow(Notifier).to receive(:prepare_notifications)

      post '/api/events', headers:, as: :json, params: {
        data: {
          type: 'events',
          attributes: {
            event_type: 'MoveAccept',
            occurred_at: '2019-06-16T10:20:30+01:00',
            recorded_at: '2019-06-16T10:20:30+01:00',
          },
          relationships: { eventable: { data: { type: 'moves', id: move.id } } },
        },
      }

      expect(response).to have_http_status(:created)
      expect(Notifier).not_to have_received(:prepare_notifications).with(hash_including(topic: move, action_name: 'cross_supplier_remove'))
    end
  end

  context 'when it is a MoveRedirect' do
    let(:headers) do
      {
        'CONTENT_TYPE': ApiController::CONTENT_TYPE,
        'Accept': 'application/vnd.api+json; version=2',
        'Authorization' => 'Bearer spoofed-token',
      }
    end

    context 'when redirecting a cross-supplier move' do
      let(:initial_supplier) { create(:supplier, :serco) }
      let(:receiving_supplier) { create(:supplier, :geoamey) }
      let(:other_supplier) { create(:supplier) }
      let(:from_location) { create(:location, :prison, suppliers: [initial_supplier]) }

      [
        ['prison to the same supplier court', :prison, :court, :receiving_supplier, %w[cross_supplier_add]],
        ['prison to a different supplier court', :prison, :court, :other_supplier, %w[cross_supplier_add cross_supplier_remove]],
        ['court to prison', :court, :prison, :receiving_supplier, %w[cross_supplier_remove]],
        ['prison to another prison', :prison, :prison, :receiving_supplier, %w[cross_supplier_remove]],
        ['prison to the origin supplier prison', :prison, :prison, :initial_supplier, %w[cross_supplier_remove]],
        ['court to another court with the same supplier', :court, :court, :receiving_supplier, []],
        ['court to a different supplier court', :court, :court, :other_supplier, %w[cross_supplier_add cross_supplier_remove]],
      ].each do |name, old_type, new_type, new_supplier, expected_actions|
        context "when redirected from #{name}" do
          let(:old_to_location) { create(:location, old_type, suppliers: [receiving_supplier]) }
          let(:new_location) { create(:location, new_type, suppliers: [public_send(new_supplier)]) }
          let(:move_trait) { old_type == :court ? :court_appearance : :prison_transfer }
          let(:move) { create(:move, move_trait, from_location:, to_location: old_to_location) }
          let(:new_move_type) { new_type == :court ? 'court_appearance' : 'prison_transfer' }

          it 'requests the appropriate cross-supplier notifications' do
            allow(Notifier).to receive(:prepare_notifications)
            post '/api/events', headers:, as: :json, params: {
              data: {
                type: 'events',
                attributes: {
                  event_type: 'MoveRedirect',
                  occurred_at: '2019-06-16T10:20:30+01:00',
                  recorded_at: '2019-06-16T10:20:30+01:00',
                  details: { move_type: new_move_type },
                },
                relationships: {
                  eventable: { data: { type: 'moves', id: move.id } },
                  to_location: { data: { type: 'locations', id: new_location.id } },
                },
              },
            }

            expect(response).to have_http_status(:created)
            expect(move.reload.to_location).to eq(new_location)
            %w[cross_supplier_add cross_supplier_remove].each do |action|
              expectation = expect(Notifier)
              if expected_actions.include?(action)
                args = { topic: move, action_name: action }
                args[:removal_supplier_ids] = [receiving_supplier.id] if action == 'cross_supplier_remove'
                expectation.to have_received(:prepare_notifications).once.with(**args)
              else
                expectation.not_to have_received(:prepare_notifications).with(hash_including(topic: move, action_name: action))
              end
            end
          end
        end
      end
    end

    context 'when the move becomes cross-supplier' do
      let(:initial_supplier) { create(:supplier, :serco) }
      let(:receiving_supplier) { create(:supplier, :geoamey) }
      let(:from_location) { create(:location, :court, suppliers: [initial_supplier]) }
      let(:old_to_location) { create(:location, :court, suppliers: [initial_supplier]) }
      let(:new_location) { create(:location, :court, suppliers: [receiving_supplier]) }
      let(:move) { create(:move, :court_appearance, from_location:, to_location: old_to_location) }

      before do
        # Pre-existing events to make sure we don't send new notifications for all of them
        create(
          :event_move_redirect,
          eventable: move,
          occurred_at: '2019-01-01',
          recorded_at: '2019-01-01',
          details: {
            to_location_id: new_location.id,
          },
        )
        create(
          :event_move_redirect,
          eventable: move,
          occurred_at: '2019-01-02',
          recorded_at: '2019-01-02',
          details: {
            to_location_id: old_to_location.id,
          },
        )

        allow(Notifier).to receive(:prepare_notifications)

        post(
          '/api/events',
          headers:,
          params: {
            data: {
              type: 'events',
              attributes: {
                event_type: 'MoveRedirect',
                occurred_at: '2019-06-16T10:20:30+01:00',
                recorded_at: '2019-06-16T10:20:30+01:00',
              },
              relationships: {
                eventable: { data: { type: 'moves', id: move.id } },
                to_location: { data: { type: 'locations', id: new_location.id } },
              },
            },
          },
          as: :json,
        )
      end

      it 'requests a cross-supplier add notification' do
        event = GenericEvent::MoveRedirect.order(:created_at).last
        expect(Notifier).to have_received(:prepare_notifications).once.with(topic: move, action_name: 'update')
        expect(Notifier).to have_received(:prepare_notifications).once.with(topic: move, action_name: 'cross_supplier_add')
        expect(Notifier).to have_received(:prepare_notifications).once.with(topic: event, action_name: 'create_event')
      end
    end

    context 'when the move ceases to be cross-supplier' do
      let(:initial_supplier) { create(:supplier, :serco) }
      let(:receiving_supplier) { create(:supplier, :geoamey) }
      let(:from_location) { create(:location, :court, suppliers: [initial_supplier]) }
      let(:old_to_location) { create(:location, :court, suppliers: [receiving_supplier]) }
      let(:new_location) { create(:location, :court, suppliers: [initial_supplier]) }
      let(:move) { create(:move, :court_appearance, from_location:, to_location: old_to_location) }

      before do
        # Pre-existing events to make sure we don't send new notifications for all of them
        create(
          :event_move_redirect,
          eventable: move,
          occurred_at: '2019-01-01',
          recorded_at: '2019-01-01',
          details: {
            to_location_id: new_location.id,
          },
        )
        create(
          :event_move_redirect,
          eventable: move,
          occurred_at: '2019-01-02',
          recorded_at: '2019-01-02',
          details: {
            to_location_id: old_to_location.id,
          },
        )

        allow(Notifier).to receive(:prepare_notifications)

        post(
          '/api/events',
          headers:,
          params: {
            data: {
              type: 'events',
              attributes: {
                event_type: 'MoveRedirect',
                occurred_at: '2019-06-16T10:20:30+01:00',
                recorded_at: '2019-06-16T10:20:30+01:00',
              },
              relationships: {
                eventable: { data: { type: 'moves', id: move.id } },
                to_location: { data: { type: 'locations', id: new_location.id } },
              },
            },
          },
          as: :json,
        )
      end

      it 'requests a cross-supplier removal notification' do
        event = GenericEvent::MoveRedirect.order(:created_at).last
        expect(Notifier).to have_received(:prepare_notifications).once.with(topic: move, action_name: 'update')
        expect(Notifier).to have_received(:prepare_notifications).once.with(topic: move, action_name: 'cross_supplier_remove', removal_supplier_ids: [receiving_supplier.id])
        expect(Notifier).to have_received(:prepare_notifications).once.with(topic: event, action_name: 'create_event')
      end
    end
  end
end

# frozen_string_literal: true

class Notifier
  extend QueueDeterminer

  def self.with_cross_supplier_notifications(eventable)
    unless eventable.is_a?(Move)
      yield
      eventable.reload
      return
    end

    was_cross_supplier = eventable.cross_supplier?
    was_notifiable = eventable.cross_supplier_to_notifiable_location?
    previous_to_location_id = eventable.to_location_id
    previous_supplier_ids = was_cross_supplier ? (eventable.to_location&.supplier_ids || []) : []

    yield
    eventable.reload

    is_notifiable = eventable.cross_supplier_to_notifiable_location?
    destination_changed = was_cross_supplier && previous_to_location_id != eventable.to_location_id
    current_supplier_ids = is_notifiable ? eventable.to_location.supplier_ids : []
    removal_supplier_ids = previous_supplier_ids - current_supplier_ids

    if is_notifiable && (!was_notifiable || (destination_changed && (current_supplier_ids - previous_supplier_ids).any?))
      prepare_notifications(topic: eventable, action_name: 'cross_supplier_add')
    end

    if removal_supplier_ids.any? && (destination_changed || (was_notifiable && !is_notifiable) || !eventable.cross_supplier?)
      prepare_notifications(topic: eventable, action_name: 'cross_supplier_remove', removal_supplier_ids:)
    end
  end

  def self.prepare_notifications(topic:, action_name:, removal_supplier_ids: nil)
    case topic
    when GenericEvent
      PrepareGenericEventNotificationsJob.perform_later(topic_id: topic.id, action_name:, send_emails: false, queue_as: move_queue_priority(topic.move))
    when Move
      PrepareMoveNotificationsJob.perform_later(topic_id: topic.id, action_name:, queue_as: move_queue_priority(topic), removal_supplier_ids:)
    when Person
      PreparePersonNotificationsJob.perform_later(topic_id: topic.id, action_name:, queue_as: :notifications_medium)
    when Profile
      PrepareProfileNotificationsJob.perform_later(topic_id: topic.id, action_name:, queue_as: :notifications_medium)
    when PersonEscortRecord
      send_emails = action_name == 'amend_person_escort_record'
      PreparePersonEscortRecordNotificationsJob.perform_later(topic_id: topic.id, action_name:, send_emails:, queue_as: move_queue_priority(topic.move))
    when YouthRiskAssessment
      PrepareYouthRiskAssessmentNotificationsJob.perform_later(topic_id: topic.id, action_name:, send_emails: false, queue_as: move_queue_priority(topic.move))
    when Lodging
      PrepareLodgingNotificationsJob.perform_later(topic_id: topic.id, action_name:, queue_as: :notifications_medium)
    end
  end
end

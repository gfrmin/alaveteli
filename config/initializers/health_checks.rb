require 'redis_connection'

Rails.application.config.after_initialize do
  # The periods of the first three checks differ from upstream's one day: they
  # are longer than the quiet spells that are ordinary on accessinfo.hk.
  user_last_created = HealthChecks::Checks::PeriodCheck.new(
    period: 45.days,
    failure_message: _('The last user was created over 45 days ago'),
    success_message: _('The last user was created in the last 45 days')
  ) do
    User.last.created_at
  end

  incoming_message_last_created = HealthChecks::Checks::PeriodCheck.new(
    period: 21.days,
    failure_message: _('The last incoming message was created over 21 days ' \
                       'ago'),
    success_message: _('The last incoming message was created in the last 21 ' \
                       'days')
  ) do
    IncomingMessage.last.created_at
  end

  outgoing_message_last_created = HealthChecks::Checks::PeriodCheck.new(
    period: 30.days,
    failure_message: _('The last outgoing message was created over 30 days ' \
                       'ago'),
    success_message: _('The last outgoing message was created in the last 30 ' \
                       'days')
  ) do
    OutgoingMessage.last.created_at
  end

  # Messages are created whether or not they can be sent, so the check above
  # does not notice when sending stops. This one does: it takes the oldest
  # unsent message that is newer than the last one sent. Messages that are
  # "ready" but have a last_sent_at were never meant to be sent from here (the
  # holding pen, requests added through the API).
  outgoing_message_sending = HealthChecks::Checks::PeriodCheck.new(
    period: 1.hour,
    failure_message: _('No outgoing message has been sent since one failed ' \
                       'more than 1 hour ago'),
    success_message: _('The sending of outgoing messages is not stuck')
  ) do
    last_sent_at = OutgoingMessage.where(status: 'sent').maximum(:last_sent_at)

    OutgoingMessage.where(status: 'failed').
      or(OutgoingMessage.where(status: 'ready', last_sent_at: nil)).
      where(created_at: last_sent_at..).
      minimum(:created_at) || Time.zone.now
  end

  xapian_queue_check = HealthChecks::Checks::PeriodCheck.new(
    period: 1.hour,
    failure_message: _('The Xapian indexing has been stuck for more than 1 ' \
                       'hour'),
    success_message: _('The Xapian indexing is not stuck')
  ) do
    redis = RedisConnection.instance
    last_id = redis.get('health_check_xapian_queue_last_id').to_i

    oldest_job = ActsAsXapian::ActsAsXapianJob.order(:created_at).first
    next Time.zone.now unless oldest_job

    if last_id != oldest_job.id
      redis.set('health_check_xapian_queue_last_id', oldest_job.id)
      redis.set('health_check_xapian_queue_last_changed', Time.zone.now.to_i)
    end

    last_changed = redis.get('health_check_xapian_queue_last_changed').to_i
    Time.zone.at(last_changed)
  end

  HealthChecks.add user_last_created
  HealthChecks.add incoming_message_last_created
  HealthChecks.add outgoing_message_last_created
  HealthChecks.add outgoing_message_sending
  HealthChecks.add xapian_queue_check
end

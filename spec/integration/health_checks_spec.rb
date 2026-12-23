require 'spec_helper'

RSpec.describe 'health checks' do
  before do
    # create recent content and destroy pending jobs to satisfy checks.
    FactoryBot.create(:user)
    FactoryBot.create(:info_request)
    FactoryBot.create(:incoming_message)
    ActsAsXapian::ActsAsXapianJob.destroy_all
  end

  def status
    get '/health/checks'
    response.status
  end

  it { expect(status).to eq 200 }

  {
    User => 45.days, IncomingMessage => 21.days, OutgoingMessage => 30.days
  }.each do |model, limit|
    it "should succeed when the last #{model} is under #{limit.inspect} old" do
      model.update_all(created_at: (limit - 1.hour).ago)
      expect(status).to eq 200
    end

    it "should fail when the last #{model} is over #{limit.inspect} old" do
      model.update_all(created_at: (limit + 1.hour).ago)
      expect(status).to eq 500
    end
  end

  context 'when the last outgoing message has not been sent' do
    let(:message) { OutgoingMessage.last }

    before { OutgoingMessage.update_all(last_sent_at: 3.hours.ago) }

    it 'should succeed for the first hour' do
      message.update_columns(
        status: 'ready', last_sent_at: nil, created_at: 59.minutes.ago
      )
      expect(status).to eq 200
    end

    it 'should fail after an hour when the mail server refused it' do
      message.update_columns(status: 'failed', created_at: 61.minutes.ago)
      expect(status).to eq 500
    end

    it 'should fail after an hour when sending it was interrupted' do
      message.update_columns(
        status: 'ready', last_sent_at: nil, created_at: 61.minutes.ago
      )
      expect(status).to eq 500
    end

    it 'should succeed when another message has been sent since' do
      message.update_columns(status: 'failed', created_at: 61.minutes.ago)
      OutgoingMessage.first.update_columns(last_sent_at: 1.minute.ago)
      expect(status).to eq 200
    end

    it 'should succeed when the message is only a record of one' do
      # The holding pen and requests added through the API, which are not
      # mailed from here, stay "ready" with a last_sent_at.
      message.update_columns(status: 'ready', created_at: 61.minutes.ago)
      expect(status).to eq 200
    end
  end

  it 'should succeed when Xapain job was queued within the last hour' do
    travel_to(59.minutes.ago)
    ActsAsXapian::ActsAsXapianJob.create(
      model_id: InfoRequestEvent.first.id,
      model: 'InfoRequestEvent',
      action: 'update'
    )
    expect(status).to eq 200 # initial run to cache ID and Time in Redis

    travel_back
    expect(status).to eq 200
  end

  it 'should fail when Xapain job was queued over an hour ago' do
    travel_to(1.hour.ago)
    ActsAsXapian::ActsAsXapianJob.create(
      model_id: 1, model: 'InfoRequestEvent', action: 'update'
    )
    expect(status).to eq 200 # initial run to cache ID and Time in Redis

    travel_back
    expect(status).to eq 500
  end

  it 'should succeed when oldest Xapain job changes during the hour' do
    travel_to(1.hour.ago)
    job1 = ActsAsXapian::ActsAsXapianJob.create(
      model_id: 1, model: 'InfoRequestEvent', action: 'update'
    )
    ActsAsXapian::ActsAsXapianJob.create(
      model_id: 2, model: 'InfoRequestEvent', action: 'update'
    )
    expect(status).to eq 200 # initial run to cache ID and Time in Redis

    job1.destroy

    travel_back
    expect(status).to eq 200
  end
end

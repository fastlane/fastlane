require 'fastlane_core/analytics/analytics_session'

describe FastlaneCore::AnalyticsSession do
  let(:ingester_client) { double("ingester_client") }
  let(:session) { FastlaneCore::AnalyticsSession.new(analytics_ingester_client: ingester_client) }

  before do
    allow(session).to receive(:should_show_message?).and_return(false)
  end

  describe "#session_id" do
    it "is numeric, as required by GA4" do
      expect(session.session_id).to match(/^\d+$/)
    end
  end

  describe "#action_launched" do
    let(:launch_context) do
      FastlaneCore::ActionLaunchContext.new(
        action_name: 'gym',
        p_hash: 'some_hash',
        platform: :android,
        fastlane_client_language: :ruby
      )
    end

    it "does not post the launch event before the session is finalized" do
      expect(ingester_client).not_to receive(:post_event)

      session.action_launched(launch_context: launch_context)
    end

    it "posts a launch event with the environment params and run duration on finalize" do
      expect(ingester_client).to receive(:post_event) do |event|
        expect(event[:client_id]).to eq('some_hash')
        expect(event[:session_id]).to eq(session.session_id)
        expect(event[:name]).to eq(:launch)
        expect(event[:engagement_time_msec]).to be_kind_of(Integer)
        expect(event[:engagement_time_msec]).to be >= 0
        expect(event[:params][:fastlane_client_language]).to eq(:ruby)
        expect(event[:params][:build_tool_version]).to eq('android')
        expect(event[:params][:ruby_version]).to eq(RUBY_VERSION)
        expect(event[:params][:fastlane_version]).to eq(Fastlane::VERSION)
        nil
      end

      session.action_launched(launch_context: launch_context)
      session.finalize_session
    end

    it "measures engagement time with the monotonic clock when the wall clock jumps" do
      wall_time = Time.at(1000)
      allow(Time).to receive(:now) { wall_time }
      allow(Process).to receive(:clock_gettime).with(Process::CLOCK_MONOTONIC).and_return(100.0, 105.0)
      expect(ingester_client).to receive(:post_event) do |event|
        expect(event[:engagement_time_msec]).to eq(5000)
        nil
      end

      timed_session = described_class.new(analytics_ingester_client: ingester_client)
      allow(timed_session).to receive(:should_show_message?).and_return(false)
      timed_session.action_launched(launch_context: launch_context)
      wall_time = Time.at(500)
      timed_session.finalize_session
    end

    it "only sends the launch event once per session" do
      expect(ingester_client).to receive(:post_event).once.and_return(nil)

      session.action_launched(launch_context: launch_context)
      session.action_launched(launch_context: launch_context)
      session.finalize_session
      session.finalize_session
    end

    it "does not send an event when p_hash is nil" do
      launch_context.p_hash = nil
      expect(ingester_client).not_to receive(:post_event)

      session.action_launched(launch_context: launch_context)
      session.finalize_session
    end

    it "does not send an event when no action was launched" do
      expect(ingester_client).not_to receive(:post_event)

      session.finalize_session
    end
  end
end

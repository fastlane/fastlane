describe 'Creating an App Store asset after a server error' do
  let(:client) { double('client') }
  let(:upload_operations) { [{ 'method' => 'PUT' }] }

  around do |example|
    Dir.mktmpdir do |dir|
      @path = File.join(dir, 'iPhone-01.png')
      File.binwrite(@path, 'png bytes')
      example.run
    end
  end

  before do
    allow(Spaceship::ConnectAPI::FileUploader).to receive(:upload)
  end

  def state(name)
    { 'assetDeliveryState' => { 'state' => name } }
  end

  describe Spaceship::ConnectAPI::AppScreenshot do
    def screenshot(id, state_name, file_name: 'iPhone-01.png', file_size: 9)
      described_class.new(id, { 'fileName' => file_name, 'fileSize' => file_size, 'uploadOperations' => [{ 'id' => id }] }.merge(state(state_name)))
    end

    it 'uploads to the reservation with the same file name when creating it failed' do
      allow(described_class).to receive(:sleep)
      expect(client).to receive(:post_app_screenshot).and_raise('503')
      other = screenshot('other', 'AWAITING_UPLOAD', file_name: 'iPhone-02.png')
      own = screenshot('own', 'AWAITING_UPLOAD')
      set = double('set', app_screenshots: [other, own])
      allow(Spaceship::ConnectAPI::AppScreenshotSet).to receive(:get).and_return(set)
      expect(Spaceship::ConnectAPI::FileUploader).to receive(:upload).with([{ 'id' => 'own' }], 'png bytes')
      expect(Spaceship::ConnectAPI).to receive(:patch_app_screenshot).with(app_screenshot_id: 'own', attributes: anything).and_return([screenshot('own', 'UPLOAD_COMPLETE')])

      expect(described_class.create(client: client, app_screenshot_set_id: 'set', path: @path, wait_for_processing: false).id).to eq('own')
    end

    it 'measures the recovery timeout with the monotonic clock when the wall clock jumps' do
      FastlaneSpec::Env.with_env_values('SPACESHIP_SCREENSHOT_UPLOAD_TIMEOUT' => '20') do
        allow(described_class).to receive(:sleep)
        allow(Process).to receive(:clock_gettime).with(Process::CLOCK_MONOTONIC).and_return(100.0, 105.0)
        allow(Time).to receive(:now).and_return(Time.at(1000), Time.at(5000))
        expect(client).to receive(:post_app_screenshot).and_raise('503')
        own = screenshot('own', 'AWAITING_UPLOAD')
        empty_set = double('empty set', app_screenshots: [])
        found_set = double('found set', app_screenshots: [own])
        allow(Spaceship::ConnectAPI::AppScreenshotSet).to receive(:get).and_return(empty_set, found_set)
        expect(Spaceship::ConnectAPI::FileUploader).to receive(:upload).with([{ 'id' => 'own' }], 'png bytes')
        expect(Spaceship::ConnectAPI).to receive(:patch_app_screenshot).with(app_screenshot_id: 'own', attributes: anything).and_return([screenshot('own', 'UPLOAD_COMPLETE')])

        expect(described_class.create(client: client, app_screenshot_set_id: 'set', path: @path, wait_for_processing: false).id).to eq('own')
      end
    end

    it 'accepts an upload marked done although the response failed' do
      expect(client).to receive(:post_app_screenshot).and_return([screenshot('own', 'AWAITING_UPLOAD')])
      expect(Spaceship::ConnectAPI).to receive(:patch_app_screenshot).and_raise('504')
      expect(client).to receive(:get_app_screenshot).with(app_screenshot_id: 'own').and_return([screenshot('own', 'UPLOAD_COMPLETE')])

      expect(described_class.create(client: client, app_screenshot_set_id: 'set', path: @path, wait_for_processing: false).id).to eq('own')
    end

    it 'raises the error when the upload was not marked done' do
      expect(client).to receive(:post_app_screenshot).and_return([screenshot('own', 'AWAITING_UPLOAD')])
      expect(Spaceship::ConnectAPI).to receive(:patch_app_screenshot).and_raise('504')
      expect(client).to receive(:get_app_screenshot).and_return([screenshot('own', 'AWAITING_UPLOAD')])

      expect { described_class.create(client: client, app_screenshot_set_id: 'set', path: @path, wait_for_processing: false) }.to raise_error('504')
    end
  end

  describe Spaceship::ConnectAPI::AppPreview do
    def preview(state_name)
      described_class.new('own', { 'uploadOperations' => upload_operations }.merge(state(state_name)))
    end

    it 'accepts an upload marked done although the response failed' do
      expect(client).to receive(:post_app_preview).and_return([preview('AWAITING_UPLOAD')])
      expect(client).to receive(:patch_app_preview).and_raise('504')
      expect(client).to receive(:get_app_preview).with(app_preview_id: 'own').and_return([preview('UPLOAD_COMPLETE')])

      expect(described_class.create(client: client, app_preview_set_id: 'set', path: @path, wait_for_processing: false).id).to eq('own')
    end

    context 'when setting the preview frame time code' do
      def processing(state_name, video_url: nil, errors: nil)
        attributes = { 'assetDeliveryState' => { 'state' => state_name, 'errors' => errors }.compact }
        attributes['videoUrl'] = video_url if video_url
        described_class.new('own', attributes)
      end

      before do
        allow(described_class).to receive(:sleep)
        expect(client).to receive(:post_app_preview).and_return([preview('AWAITING_UPLOAD')])
        expect(client).to receive(:patch_app_preview).with(app_preview_id: 'own', attributes: hash_including(uploaded: true)).and_return([preview('UPLOAD_COMPLETE')])
      end

      it 'waits for processing to complete, not only for a video URL, before setting it' do
        expect(client).to receive(:get_app_preview).with(app_preview_id: 'own').and_return(
          [processing('UPLOAD_COMPLETE', video_url: 'https://example.com/video.mp4')],
          [processing('COMPLETE', video_url: 'https://example.com/video.mp4')]
        )
        expect(client).to receive(:patch_app_preview).with(app_preview_id: 'own', attributes: { previewFrameTimeCode: '00:00:01:00' }).once.ordered.and_return([preview('COMPLETE')])

        described_class.create(client: client, app_preview_set_id: 'set', path: @path, frame_time_code: '00:00:01:00')

        expect(described_class).to have_received(:sleep).twice
      end

      it 'raises with Apple\'s errors when processing fails' do
        failed = processing('FAILED', errors: [{ 'code' => 'VIDEO_TOO_LONG', 'description' => 'The video is too long.' }])
        polls = 0
        allow(client).to receive(:get_app_preview).with(app_preview_id: 'own') do
          polls += 1
          raise 'kept polling a preview that failed processing' if polls > 1

          [failed]
        end

        expect do
          described_class.create(client: client, app_preview_set_id: 'set', path: @path, frame_time_code: '00:00:01:00')
        end.to raise_error("Error processing app preview 'iPhone-01.png'. VIDEO_TOO_LONG - The video is too long.")
      end

      def with_video(asset_state, video_state, errors: nil)
        attributes = {
          'assetDeliveryState' => { 'state' => asset_state },
          'videoDeliveryState' => { 'state' => video_state, 'errors' => errors }.compact
        }
        described_class.new('own', attributes)
      end

      it 'waits for the video to finish processing, not only the asset, before setting it' do
        expect(client).to receive(:get_app_preview).with(app_preview_id: 'own').and_return(
          [with_video('COMPLETE', 'PROCESSING')],
          [with_video('COMPLETE', 'COMPLETE')]
        )
        expect(client).to receive(:patch_app_preview).with(app_preview_id: 'own', attributes: { previewFrameTimeCode: '00:00:01:00' }).once.ordered.and_return([preview('COMPLETE')])

        described_class.create(client: client, app_preview_set_id: 'set', path: @path, frame_time_code: '00:00:01:00')

        expect(described_class).to have_received(:sleep).twice
      end

      it 'raises with Apple\'s errors when the video fails processing' do
        failed = with_video('COMPLETE', 'FAILED', errors: [{ 'code' => 'VIDEO_TOO_LONG', 'description' => 'The video is too long.' }])
        expect(client).to receive(:get_app_preview).with(app_preview_id: 'own').once.and_return([failed])

        expect do
          described_class.create(client: client, app_preview_set_id: 'set', path: @path, frame_time_code: '00:00:01:00')
        end.to raise_error("Error processing app preview 'iPhone-01.png'. VIDEO_TOO_LONG - The video is too long.")
      end

      it 'stops waiting after 20 minutes and raises with the last states seen' do
        allow(Process).to receive(:clock_gettime).with(Process::CLOCK_MONOTONIC).and_return(0.0, 600.0, 1200.0)
        expect(client).to receive(:get_app_preview).with(app_preview_id: 'own').once.and_return([with_video('COMPLETE', 'PROCESSING')])
        expect(client).not_to receive(:patch_app_preview).with(app_preview_id: 'own', attributes: hash_including(:previewFrameTimeCode))

        expect do
          described_class.create(client: client, app_preview_set_id: 'set', path: @path, frame_time_code: '00:00:01:00')
        end.to raise_error("App preview 'iPhone-01.png' did not finish processing in 20 minutes (asset COMPLETE, video PROCESSING). " \
                           "Set SPACESHIP_PREVIEW_PROCESSING_TIMEOUT to wait longer.")
      end

      it 'waits longer when SPACESHIP_PREVIEW_PROCESSING_TIMEOUT says so' do
        FastlaneSpec::Env.with_env_values('SPACESHIP_PREVIEW_PROCESSING_TIMEOUT' => '30') do
          allow(Process).to receive(:clock_gettime).with(Process::CLOCK_MONOTONIC).and_return(0.0, 1200.0)
          expect(client).to receive(:get_app_preview).with(app_preview_id: 'own').and_return([with_video('COMPLETE', 'COMPLETE')])
          expect(client).to receive(:patch_app_preview).with(app_preview_id: 'own', attributes: { previewFrameTimeCode: '00:00:01:00' }).and_return([preview('COMPLETE')])

          described_class.create(client: client, app_preview_set_id: 'set', path: @path, frame_time_code: '00:00:01:00')
        end
      end

      it 'logs both delivery states at each poll in verbose mode' do
        allow(Spaceship::Globals).to receive(:verbose?).and_return(true)
        allow(described_class).to receive(:puts)
        expect(client).to receive(:get_app_preview).with(app_preview_id: 'own').and_return(
          [with_video('COMPLETE', 'PROCESSING')],
          [with_video('COMPLETE', 'COMPLETE')]
        )
        expect(client).to receive(:patch_app_preview).with(app_preview_id: 'own', attributes: { previewFrameTimeCode: '00:00:01:00' }).and_return([preview('COMPLETE')])

        described_class.create(client: client, app_preview_set_id: 'set', path: @path, frame_time_code: '00:00:01:00')

        expect(described_class).to have_received(:puts).with("Preview 'iPhone-01.png' processing: asset UPLOAD_COMPLETE")
        expect(described_class).to have_received(:puts).with("Preview 'iPhone-01.png' processing: asset COMPLETE, video PROCESSING")
        expect(described_class).to have_received(:puts).with("Preview 'iPhone-01.png' processing: asset COMPLETE, video COMPLETE")
      end
    end

    it 'waits for processing without setting a frame time code when none is given' do
      allow(described_class).to receive(:sleep)
      expect(client).to receive(:post_app_preview).and_return([preview('AWAITING_UPLOAD')])
      expect(client).to receive(:patch_app_preview).with(app_preview_id: 'own', attributes: hash_including(uploaded: true)).and_return([preview('UPLOAD_COMPLETE')])
      complete = described_class.new('own', state('COMPLETE').merge('videoUrl' => 'https://example.com/video.mp4'))
      expect(client).to receive(:get_app_preview).with(app_preview_id: 'own').and_return([complete])
      expect(client).not_to receive(:patch_app_preview).with(app_preview_id: 'own', attributes: hash_including(:previewFrameTimeCode))

      expect(described_class.create(client: client, app_preview_set_id: 'set', path: @path).id).to eq('own')
    end
  end

  describe Spaceship::ConnectAPI::AppClipHeaderImage do
    def header_image(state_name)
      described_class.new('own', { 'uploadOperations' => upload_operations }.merge(state(state_name)))
    end

    it 'accepts an upload marked done although the response failed' do
      expect(client).to receive(:post_app_clip_header_image).and_return([header_image('AWAITING_UPLOAD')])
      expect(Spaceship::ConnectAPI).to receive(:patch_app_clip_header_image).and_raise('504')
      expect(client).to receive(:get_app_clip_header_image).with(app_clip_header_image_id: 'own').and_return([header_image('UPLOAD_COMPLETE')])

      expect(described_class.create(client: client, app_clip_default_experience_localization_id: 'loc', path: @path, wait_for_processing: false).id).to eq('own')
    end
  end
end

require 'deliver/sync_screenshots'
require 'fakefs/spec_helpers'

describe Deliver::SyncScreenshots do
  describe '#do_replace_screenshots' do

    subject { described_class.new(app: nil, platform: nil) }

    before do
      # To emulate checksum calculation, return the given path as a checksum
      allow(Deliver::ScreenshotComparable).to receive(:calculate_checksum) { |path| path }
    end

    let(:en_US) { mock_app_store_version_localization }
    let(:app_screenshot_set_55) { mock_app_screenshot_set(display_type: Deliver::AppScreenshot::DisplayType::APP_IPHONE_55) }
    let(:app_screenshot_set_65) { mock_app_screenshot_set(display_type: Deliver::AppScreenshot::DisplayType::APP_IPHONE_65) }

    context 'ASC has nothing and going to add screenshots' do
      let(:screenshots) do
        [
          mock_screenshot(path: '5.5_1.jpg', display_type: Deliver::AppScreenshot::DisplayType::APP_IPHONE_55),
          mock_screenshot(path: '5.5_2.jpg', display_type: Deliver::AppScreenshot::DisplayType::APP_IPHONE_55),
          mock_screenshot(path: '6.5_1.jpg', display_type: Deliver::AppScreenshot::DisplayType::APP_IPHONE_65),
          mock_screenshot(path: '6.5_2.jpg', display_type: Deliver::AppScreenshot::DisplayType::APP_IPHONE_65)
        ]
      end

      let(:iterator) do
        mock_app_screenshot_iterator(
          each_app_screenshot: [
          ],
          each_local_screenshot: [
            [en_US, app_screenshot_set_55, screenshots[0], 0],
            [en_US, app_screenshot_set_55, screenshots[1], 1],
            [en_US, app_screenshot_set_65, screenshots[2], 0],
            [en_US, app_screenshot_set_65, screenshots[3], 1]
          ]
        )
      end

      it 'should enqueue upload jobs for the screenshots that do not exist on App Store Connect' do
        delete_worker = mock_queue_worker([])
        upload_worker = mock_queue_worker([Deliver::SyncScreenshots::UploadScreenshotJob.new(app_screenshot_set_55, screenshots[0].path),
                                           Deliver::SyncScreenshots::UploadScreenshotJob.new(app_screenshot_set_55, screenshots[1].path),
                                           Deliver::SyncScreenshots::UploadScreenshotJob.new(app_screenshot_set_65, screenshots[2].path),
                                           Deliver::SyncScreenshots::UploadScreenshotJob.new(app_screenshot_set_65, screenshots[3].path)])
        subject.do_replace_screenshots(iterator, screenshots, delete_worker, upload_worker)
      end
    end

    context 'ASC has a screenshot on each screenshot set and going to add another screenshot' do
      let(:screenshots) do
        [
          mock_screenshot(path: '5.5_1.jpg', display_type: Deliver::AppScreenshot::DisplayType::APP_IPHONE_55),
          mock_screenshot(path: '5.5_2.jpg', display_type: Deliver::AppScreenshot::DisplayType::APP_IPHONE_55),
          mock_screenshot(path: '6.5_1.jpg', display_type: Deliver::AppScreenshot::DisplayType::APP_IPHONE_65),
          mock_screenshot(path: '6.5_2.jpg', display_type: Deliver::AppScreenshot::DisplayType::APP_IPHONE_65)
        ]
      end

      let(:iterator) do
        mock_app_screenshot_iterator(
          each_app_screenshot: [
            [en_US, app_screenshot_set_55, mock_app_screenshot(path: '5.5_1.jpg')],
            [en_US, app_screenshot_set_65, mock_app_screenshot(path: '6.5_1.jpg')]
          ],
          each_local_screenshot: [
            [en_US, app_screenshot_set_55, screenshots[0], 0],
            [en_US, app_screenshot_set_55, screenshots[1], 1],
            [en_US, app_screenshot_set_65, screenshots[2], 0],
            [en_US, app_screenshot_set_65, screenshots[3], 1]
          ]
        )
      end

      it 'should enqueue upload jobs for the screenshots that do not exist on App Store Connect' do
        delete_worker = mock_queue_worker([])
        upload_worker = mock_queue_worker([Deliver::SyncScreenshots::UploadScreenshotJob.new(app_screenshot_set_55, screenshots[1].path),
                                           Deliver::SyncScreenshots::UploadScreenshotJob.new(app_screenshot_set_65, screenshots[3].path)])
        subject.do_replace_screenshots(iterator, screenshots, delete_worker, upload_worker)
      end
    end

    context 'ASC has screenshots but the user has nothing locally' do
      let(:screenshots) do
        []
      end

      let(:app_screenshots) do
        [
          mock_app_screenshot(path: '5.5_1.jpg'),
          mock_app_screenshot(path: '6.5_1.jpg')
        ]
      end

      let(:iterator) do
        mock_app_screenshot_iterator(
          each_app_screenshot: [
            [en_US, app_screenshot_set_55, app_screenshots[0]],
            [en_US, app_screenshot_set_65, app_screenshots[1]]
          ],
          each_local_screenshot: [
          ]
        )
      end

      it 'should enqueue delete jobs for the screenshots that do not exist on local' do
        delete_worker = mock_queue_worker([Deliver::SyncScreenshots::DeleteScreenshotJob.new(app_screenshots[0], en_US.locale),
                                           Deliver::SyncScreenshots::DeleteScreenshotJob.new(app_screenshots[1], en_US.locale)])
        upload_worker = mock_queue_worker([])
        subject.do_replace_screenshots(iterator, screenshots, delete_worker, upload_worker)
      end
    end

    context 'ASC has some screenshots and the user replaces some of them' do
      let(:app_screenshots) do
        [
          mock_app_screenshot(path: '5.5_1.jpg'),
          mock_app_screenshot(path: '5.5_2.jpg'),
          mock_app_screenshot(path: '6.5_1.jpg'),
          mock_app_screenshot(path: '6.5_2.jpg')
        ]
      end

      let(:screenshots) do
        [
          mock_screenshot(path: '5.5_1.jpg', display_type: Deliver::AppScreenshot::DisplayType::APP_IPHONE_55),
          mock_screenshot(path: '5.5_2_improved.jpg', display_type: Deliver::AppScreenshot::DisplayType::APP_IPHONE_55),
          mock_screenshot(path: '6.5_1.jpg', display_type: Deliver::AppScreenshot::DisplayType::APP_IPHONE_65),
          mock_screenshot(path: '6.5_2_improved.jpg', display_type: Deliver::AppScreenshot::DisplayType::APP_IPHONE_65)
        ]
      end

      let(:iterator) do
        mock_app_screenshot_iterator(
          each_app_screenshot: [
            [en_US, app_screenshot_set_55, app_screenshots[0]],
            [en_US, app_screenshot_set_55, app_screenshots[1]],
            [en_US, app_screenshot_set_65, app_screenshots[2]],
            [en_US, app_screenshot_set_65, app_screenshots[3]]
          ],
          each_local_screenshot: [
            [en_US, app_screenshot_set_55, screenshots[0], 0],
            [en_US, app_screenshot_set_55, screenshots[1], 1],
            [en_US, app_screenshot_set_65, screenshots[2], 0],
            [en_US, app_screenshot_set_65, screenshots[3], 1]
          ]
        )
      end

      it 'should enqueue both delete and upload jobs to keep them up-to-date' do
        delete_worker = mock_queue_worker([Deliver::SyncScreenshots::DeleteScreenshotJob.new(app_screenshots[1], en_US.locale),
                                           Deliver::SyncScreenshots::DeleteScreenshotJob.new(app_screenshots[3], en_US.locale)])
        upload_worker = mock_queue_worker([Deliver::SyncScreenshots::UploadScreenshotJob.new(app_screenshot_set_55, screenshots[1].path),
                                           Deliver::SyncScreenshots::UploadScreenshotJob.new(app_screenshot_set_65, screenshots[3].path)])
        subject.do_replace_screenshots(iterator, screenshots, delete_worker, upload_worker)
      end
    end

    context 'ASC has a screenshot in another screenshot set than the local one' do
      let(:screenshots) { [mock_screenshot(path: '1.jpg', display_type: Deliver::AppScreenshot::DisplayType::APP_IPHONE_55)] }
      let(:app_screenshots) { [mock_app_screenshot(path: '1.jpg')] }
      let(:iterator) do
        mock_app_screenshot_iterator(
          each_app_screenshot: [[en_US, app_screenshot_set_65, app_screenshots[0]]],
          each_local_screenshot: [[en_US, app_screenshot_set_55, screenshots[0], 0]]
        )
      end

      it 'should move it to the local one\'s screenshot set' do
        delete_worker = mock_queue_worker([Deliver::SyncScreenshots::DeleteScreenshotJob.new(app_screenshots[0], en_US.locale)])
        upload_worker = mock_queue_worker([Deliver::SyncScreenshots::UploadScreenshotJob.new(app_screenshot_set_55, screenshots[0].path)])
        subject.do_replace_screenshots(iterator, screenshots, delete_worker, upload_worker)
      end
    end

    context 'ASC has two copies of a local screenshot in its screenshot set' do
      let(:screenshots) { [mock_screenshot(path: '1.jpg', display_type: Deliver::AppScreenshot::DisplayType::APP_IPHONE_55)] }
      let(:app_screenshots) { [mock_app_screenshot(path: '1.jpg', complete: false), mock_app_screenshot(path: '1.jpg', complete: true)] }
      let(:iterator) do
        mock_app_screenshot_iterator(
          each_app_screenshot: [[en_US, app_screenshot_set_55, app_screenshots[0]], [en_US, app_screenshot_set_55, app_screenshots[1]]],
          each_local_screenshot: [[en_US, app_screenshot_set_55, screenshots[0], 0]]
        )
      end

      it 'should delete the extra copy and keep the processed one' do
        delete_worker = mock_queue_worker([Deliver::SyncScreenshots::DeleteScreenshotJob.new(app_screenshots[0], en_US.locale)])
        upload_worker = mock_queue_worker([])
        subject.do_replace_screenshots(iterator, screenshots, delete_worker, upload_worker)
      end
    end

    def mock_app_screenshot_iterator(each_app_screenshot: [], each_local_screenshot: [])
      iterator = double('Deliver::AppScreenshotIterator')

      enumerator1 = each_app_screenshot.to_enum
      allow(iterator).to receive(:each_app_screenshot) do |&arg|
        next(enumerator1.to_a) unless arg
        arg.call(*enumerator1.next)
      end

      enumerator2 = each_local_screenshot.to_enum
      allow(iterator).to receive(:each_local_screenshot) do |&arg|
        next(enumerator2.to_a) unless arg
        arg.call(*enumerator2.next)
      end

      iterator
    end

    def mock_queue_worker(enqueued_jobs)
      queue_worker = double('FastlaneCore::QueueWorker')
      expect(queue_worker).to receive(:batch_enqueue).with(enqueued_jobs)
      expect(queue_worker).to receive(:start)
      queue_worker
    end

    def mock_app_screenshot(path: '/path/to/screenshot', complete: true)
      screenshot = double(
        'Spaceship::ConnectAPI::AppScreenshot',
        file_name: path,
        complete?: complete,
        source_file_checksum: path # To match the behavior of stubbing checksum calculation, use given path as a checksum
      )
      allow(screenshot).to receive(:kind_of?).with(Spaceship::ConnectAPI::AppScreenshot).and_return(true)
      screenshot
    end

    def mock_screenshot(path: '/path/to/screenshot', language: 'en-US', display_type: Deliver::AppScreenshot::DisplayType::APP_IPHONE_55)
      screenshot = double(
        'Deliver::AppScreenshot',
        path: path,
        language: language,
        display_type: display_type
      )
      allow(screenshot).to receive(:kind_of?).with(Deliver::AppScreenshot).and_return(true)
      screenshot
    end

    def mock_app_store_version_localization(locale: 'en-US', app_screenshot_sets: [])
      double(
        'Spaceship::ConnectAPI::AppStoreVersionLocalization',
        locale: locale,
        get_app_screenshot_sets: app_screenshot_sets
      )
    end

    def mock_app_screenshot_set(display_type: Spaceship::ConnectAPI::AppScreenshotSet::DisplayType::APP_IPHONE_55, app_screenshots: [])
      app_screenshot_set = double(
        'Spaceship::ConnectAPI::AppScreenshotSet',
        screenshot_display_type: display_type,
        app_screenshots: app_screenshots
      )
      allow(app_screenshot_set).to receive(:kind_of?).with(Spaceship::ConnectAPI::AppScreenshotSet).and_return(true)
      app_screenshot_set
    end
  end

  describe 'log lines' do
    subject { described_class.new }

    it 'prints the processing status before showing the waiting spinner, not while it spins' do
      shot = ->(state) { double('Spaceship::ConnectAPI::AppScreenshot', asset_delivery_state: { 'state' => state }, source_file_checksum: 'abc', error?: false) }
      iterator = double('Deliver::AppScreenshotIterator')
      allow(iterator).to receive(:each_app_screenshot).and_return([[nil, nil, shot.call('UPLOAD_COMPLETE')]], [[nil, nil, shot.call('COMPLETE')]])
      expect(UI).to receive(:message).with(/There are still incomplete screenshots/).ordered
      expect(FastlaneCore::Helper).to receive(:with_loading_indicator).with('Waiting for all the screenshots processed...').ordered.and_yield
      expect(subject).to receive(:sleep).with(6)

      expect(subject.wait_for_complete(iterator).screenshot_count).to eq(1)
    end

    it 'names a deleted screenshot by locale and file name' do
      app_screenshot = double('Spaceship::ConnectAPI::AppScreenshot', id: 'abc-123', file_name: 'iPhone-04.png', delete!: nil)
      allow(UI).to receive(:verbose)
      expect(UI).to receive(:message).with(%r{\ADeleted 'cs/iPhone-04\.png' \([\d.e-]+ secs\)\z})

      worker = subject.send(:create_delete_worker)
      worker.batch_enqueue([Deliver::SyncScreenshots::DeleteScreenshotJob.new(app_screenshot, 'cs')])
      worker.start
    end

    it 'logs a failed upload and goes on with the others, so the retry can upload it again' do
      failing_set = double('Spaceship::ConnectAPI::AppScreenshotSet')
      allow(failing_set).to receive(:upload_screenshot).and_raise(Spaceship::InternalServerError, 'Server error got 500')
      other_set = double('Spaceship::ConnectAPI::AppScreenshotSet')
      expect(other_set).to receive(:upload_screenshot).with(path: 'en-US/iPhone-02.png', wait_for_processing: false)
      allow(UI).to receive(:verbose)
      allow(UI).to receive(:message)
      expect(UI).to receive(:error).with("Couldn't upload 'en-US/iPhone-01.png': Server error got 500")

      worker = subject.send(:create_upload_worker)
      worker.batch_enqueue([
                             Deliver::SyncScreenshots::UploadScreenshotJob.new(failing_set, 'en-US/iPhone-01.png'),
                             Deliver::SyncScreenshots::UploadScreenshotJob.new(other_set, 'en-US/iPhone-02.png')
                           ])
      expect { worker.start }.not_to raise_error
    end

    it 'reports the delete duration with the monotonic clock when the wall clock jumps' do
      app_screenshot = double('Spaceship::ConnectAPI::AppScreenshot', id: 'abc-123', file_name: 'iPhone-04.png', delete!: nil)
      allow(Process).to receive(:clock_gettime).with(Process::CLOCK_MONOTONIC).and_return(100.0, 105.0)
      allow(Time).to receive(:now).and_return(Time.at(1000), Time.at(500))
      allow(UI).to receive(:verbose)
      expect(UI).to receive(:message).with("Deleted 'cs/iPhone-04.png' (5.0 secs)")

      worker = subject.send(:create_delete_worker)
      worker.batch_enqueue([Deliver::SyncScreenshots::DeleteScreenshotJob.new(app_screenshot, 'cs')])
      worker.start
    end
  end

  describe '#wait_for_complete' do
    def app_screenshot(state, checksum: 'abc')
      double('Spaceship::ConnectAPI::AppScreenshot', asset_delivery_state: { 'state' => state }, source_file_checksum: checksum, error?: state == 'FAILED')
    end

    def iterator_returning(*polls)
      iterator = double('Deliver::AppScreenshotIterator')
      allow(iterator).to receive(:each_app_screenshot).and_return(*polls.map { |shots| shots.map { |shot| [nil, nil, shot] } })
      iterator
    end

    it 'waits until a processed screenshot has its checksum' do
      subject = described_class.new
      iterator = iterator_returning([app_screenshot('COMPLETE', checksum: nil)], [app_screenshot('COMPLETE')])
      expect(subject).to receive(:sleep).once

      result = subject.wait_for_complete(iterator)
      expect(result.screenshot_count).to eq(1)
      expect(result.failing_screenshots).to be_empty
    end

    it 'waits at most a minute between checks' do
      subject = described_class.new
      polls = Array.new(8) { [app_screenshot('UPLOAD_COMPLETE')] } + [[app_screenshot('COMPLETE')]]
      iterator = iterator_returning(*polls)
      intervals = []
      allow(subject).to receive(:sleep) { |interval| intervals << interval }

      subject.wait_for_complete(iterator)
      expect(intervals).to eq([6, 7, 9, 13, 21, 37, 60, 60])
    end

    it 'stops waiting after the processing timeout and retries the unprocessed screenshots' do
      subject = described_class.new(processing_timeout: 0)
      stuck = app_screenshot('UPLOAD_COMPLETE')
      iterator = iterator_returning([app_screenshot('COMPLETE'), stuck])
      expect(subject).not_to receive(:sleep)

      result = subject.wait_for_complete(iterator)
      expect(result.failing_screenshots).to eq([stuck])
      expect(result.processing?).to be(true)
    end

    it 'measures the processing timeout with the monotonic clock when the wall clock jumps' do
      subject = described_class.new(processing_timeout: 30)
      stuck = app_screenshot('UPLOAD_COMPLETE')
      complete = app_screenshot('COMPLETE')
      iterator = iterator_returning([stuck], [complete])
      allow(Process).to receive(:clock_gettime).with(Process::CLOCK_MONOTONIC).and_return(100.0, 105.0)
      allow(Time).to receive(:now).and_return(Time.at(1000), Time.at(5000))
      expect(subject).to receive(:sleep).once

      result = subject.wait_for_complete(iterator)
      expect(result.screenshot_count).to eq(1)
      expect(result.failing_screenshots).to be_empty
    end
  end

  describe '#replace_screenshots' do
    subject { described_class.new }

    it 'names the counts, states and failing screenshots when retries run out' do
      failing = double('Spaceship::ConnectAPI::AppScreenshot', file_name: 'iPhone-04.png', error_messages: ['IMAGE_TOOL_FAILURE - could not read'], delete!: nil)
      result = Deliver::SyncScreenshots::UploadResult.new(asset_delivery_state_counts: { 'COMPLETE' => 1, 'FAILED' => 1 }, failing_screenshots: [failing])
      allow(subject).to receive(:create_delete_worker)
      allow(subject).to receive(:create_upload_worker)
      expect(subject).to receive(:do_replace_screenshots).exactly(4).times
      allow(subject).to receive(:wait_for_complete).and_return(result)
      allow(subject).to receive(:screenshots_to_sync).and_return([[], []])
      expect(UI).to receive(:important).with(/Retrying the screenshot upload \(2 local screenshots, 1 processed/).exactly(3).times
      expect(UI).to receive(:error).with("App Store Connect failed to process 'iPhone-04.png': IMAGE_TOOL_FAILURE - could not read").exactly(4).times

      expect { subject.replace_screenshots(double('iterator'), [double, double]) }
        .to raise_error(FastlaneCore::Interface::FastlaneCrash, /after retrying \(2 local screenshots, 1 processed on App Store Connect, states: .*"FAILED" ?=> ?1/)
    end
  end

  describe '#replace_screenshots listing' do
    subject { described_class.new }

    it 'names the screenshots that still differ' do
      result = Deliver::SyncScreenshots::UploadResult.new(asset_delivery_state_counts: { 'COMPLETE' => 1 }, failing_screenshots: [])
      allow(subject).to receive(:create_delete_worker)
      allow(subject).to receive(:create_upload_worker)
      allow(subject).to receive(:do_replace_screenshots)
      allow(subject).to receive(:wait_for_complete).and_return(result)
      allow(subject).to receive(:screenshots_to_sync).and_return([[double(path: 'en-US/APP_IPHONE_65/2.png')], [double(path: 'en-US/APP_IPHONE_55/1.png')]])
      allow(UI).to receive(:important)
      expect(UI).to receive(:error).with('Missing on App Store Connect: en-US/APP_IPHONE_55/1.png').exactly(4).times
      expect(UI).to receive(:error).with('Not in the local screenshots: en-US/APP_IPHONE_65/2.png').exactly(4).times

      expect { subject.replace_screenshots(double('iterator'), [double, double]) }.to raise_error(FastlaneCore::Interface::FastlaneCrash)
    end
  end

  describe '#sync' do
    it 'raises an ArgumentError without an app and a platform' do
      expect(FastlaneCore::Feature).not_to receive(:enabled?)
      expect { described_class.new.sync([]) }.to raise_error(ArgumentError, /app: and platform:/)
      expect { described_class.new(app: double('app')).sync([]) }.to raise_error(ArgumentError, /app: and platform:/)
    end
  end

  describe '#sync_localizations' do
    subject { described_class.new }

    it 'replaces and sorts the screenshots of the given localizations without an app version' do
      localizations = [double('localization', locale: 'en-US')]
      screenshots = [double('Deliver::AppScreenshot', language: 'en-US')]
      iterator = double('Deliver::AppScreenshotIterator')
      expect(Deliver::AppScreenshotIterator).to receive(:new).with(localizations).and_return(iterator)
      expect(subject).to receive(:replace_screenshots).with(iterator, screenshots)
      expect(subject).to receive(:sort_screenshots).with(iterator)
      expect(subject).not_to receive(:version)

      subject.sync_localizations(localizations, screenshots)
    end
  end
end

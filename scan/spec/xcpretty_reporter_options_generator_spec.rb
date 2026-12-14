describe Scan do
  describe Scan::XCPrettyReporterOptionsGenerator, requires_xcodebuild: true do
    # Scan.config is module level and the singleton guard in spec_helper clears
    # it after every example, so the setup has to run per example rather than
    # once. Build the configuration once all the same, and put it back by
    # setting the ivars rather than assigning through Scan.config=, which runs
    # DetectValues.set_additional_default_values and shells out to xcodebuild.
    # Paying for that 26 times instead of once took this file from 5s to 48s.
    # See fastlane#30184.
    before(:all) do
      options = { project: "./scan/examples/standard/app.xcodeproj" }
      @configuration = FastlaneCore::Configuration.create(Scan::Options.available_options, options)
    end

    before(:each) do
      Scan.instance_variable_set(:@config, @configuration)
      Scan.instance_variable_set(:@cache, {})
    end

    describe "xcpretty reporter options generation" do
      it "rejects an empty report directory instead of writing to the working directory" do
        generator = Scan::XCPrettyReporterOptionsGenerator.new(false, "html", "report.html", "", false, nil)
        expect { generator.generate_reporter_options }.to raise_error(FastlaneCore::Interface::FastlaneError, "The path is empty")
      end

      it "generates options for the junit tempfile report required by scan" do
        generator = Scan::XCPrettyReporterOptionsGenerator.new(false, "html", "report.html", "/test_output", false, nil)
        reporter_options = generator.generate_reporter_options
        temp_junit_report = Scan.cache[:temp_junit_report]

        expect(temp_junit_report).not_to(be_nil)
        expect(reporter_options).to end_with([
                                               "--report junit",
                                               "--output #{temp_junit_report.shellescape}"
                                             ])
      end

      it "generates options for a custom junit report with default file name" do
        generator = Scan::XCPrettyReporterOptionsGenerator.new(false, "junit", nil, "/test_output", false, nil)
        reporter_options = generator.generate_reporter_options

        expect(reporter_options).to start_with([
                                                 "--report junit",
                                                 "--output /test_output/report.junit"
                                               ])
      end

      it "generates options for a custom junit report with custom file name" do
        generator = Scan::XCPrettyReporterOptionsGenerator.new(false, "junit", "junit.xml", "/test_output", false, nil)
        reporter_options = generator.generate_reporter_options

        expect(reporter_options).to start_with([
                                                 "--report junit",
                                                 "--output /test_output/junit.xml"
                                               ])
      end

      it "generates options for a custom html report with default file name" do
        generator = Scan::XCPrettyReporterOptionsGenerator.new(false, "html", nil, "/test_output", false, nil)
        reporter_options = generator.generate_reporter_options

        expect(reporter_options).to start_with([
                                                 "--report html",
                                                 "--output /test_output/report.html"
                                               ])
      end

      it "generates options for a custom html report with custom file name" do
        generator = Scan::XCPrettyReporterOptionsGenerator.new(false, "html", "custom_report.html", "/test_output", false, nil)
        reporter_options = generator.generate_reporter_options

        expect(reporter_options).to start_with([
                                                 "--report html",
                                                 "--output /test_output/custom_report.html"
                                               ])
      end

      it "generates options for a custom json-compilation-database file with default file name" do
        generator = Scan::XCPrettyReporterOptionsGenerator.new(false, "json-compilation-database", nil, "/test_output", false, nil)
        reporter_options = generator.generate_reporter_options

        expect(reporter_options).to start_with([
                                                 "--report json-compilation-database",
                                                 "--output /test_output/report.json-compilation-database"
                                               ])
      end

      it "generates options for a custom json-compilation-database file with a custom file name" do
        generator = Scan::XCPrettyReporterOptionsGenerator.new(false, "json-compilation-database", "custom_report.json", "/test_output", false, nil)
        reporter_options = generator.generate_reporter_options

        expect(reporter_options).to start_with([
                                                 "--report json-compilation-database",
                                                 "--output /test_output/custom_report.json"
                                               ])
      end

      it "generates options for a custom json-compilation-database file with a clang naming convention" do
        generator = Scan::XCPrettyReporterOptionsGenerator.new(false, "json-compilation-database", "ignore_custom_name_here.json", "/test_output", true, nil)
        reporter_options = generator.generate_reporter_options

        expect(reporter_options).to start_with([
                                                 "--report json-compilation-database",
                                                 "--output /test_output/compile_commands.json"
                                               ])
      end

      it "generates options for a multiple reports with default file names" do
        generator = Scan::XCPrettyReporterOptionsGenerator.new(false, "html,junit", nil, "/test_output", true, nil)
        reporter_options = generator.generate_reporter_options

        expect(reporter_options).to start_with([
                                                 "--report html",
                                                 "--output /test_output/report.html",
                                                 "--report junit",
                                                 "--output /test_output/report.junit"
                                               ])
      end

      it "generates options for a multiple reports with default file names" do
        generator = Scan::XCPrettyReporterOptionsGenerator.new(false, "html,junit", "custom_report.html,junit.xml", "/test_output", true, nil)
        reporter_options = generator.generate_reporter_options

        expect(reporter_options).to start_with([
                                                 "--report html",
                                                 "--output /test_output/custom_report.html",
                                                 "--report junit",
                                                 "--output /test_output/junit.xml"
                                               ])
      end

      it "keeps an output directory with an apostrophe and a space as one argument" do
        generator = Scan::XCPrettyReporterOptionsGenerator.new(false, "html", nil, "/Users/jane/Kaldi's Kafe/test_output", false, nil)
        args = Shellwords.split(generator.generate_reporter_options.join(" "))

        expect(args[args.index("--output") + 1]).to eq("/Users/jane/Kaldi's Kafe/test_output/report.html")
      end

      context "options passed as arrays" do
        it "generates options for the junit tempfile report required by scan" do
          generator = Scan::XCPrettyReporterOptionsGenerator.new(false, ["html"], ["report.html"], "test_output", false, nil)
          reporter_options = generator.generate_reporter_options
          temp_junit_report = Scan.cache[:temp_junit_report]

          expect(temp_junit_report).not_to(be_nil)
          expect(reporter_options).to end_with([
                                                 "--report junit",
                                                 "--output #{temp_junit_report.shellescape}"
                                               ])
        end

        it "generates options for a custom junit report with default file name" do
          generator = Scan::XCPrettyReporterOptionsGenerator.new(false, ["junit"], nil, "/test_output", false, nil)
          reporter_options = generator.generate_reporter_options

          expect(reporter_options).to start_with([
                                                   "--report junit",
                                                   "--output /test_output/report.junit"
                                                 ])
        end

        it "generates options for a custom junit report with custom file name" do
          generator = Scan::XCPrettyReporterOptionsGenerator.new(false, ["junit"], ["junit.xml"], "/test_output", false, nil)
          reporter_options = generator.generate_reporter_options

          expect(reporter_options).to start_with([
                                                   "--report junit",
                                                   "--output /test_output/junit.xml"
                                                 ])
        end

        it "generates options for a custom html report with default file name" do
          generator = Scan::XCPrettyReporterOptionsGenerator.new(false, ["html"], nil, "/test_output", false, nil)
          reporter_options = generator.generate_reporter_options

          expect(reporter_options).to start_with([
                                                   "--report html",
                                                   "--output /test_output/report.html"
                                                 ])
        end

        it "generates options for a custom html report with custom file name" do
          generator = Scan::XCPrettyReporterOptionsGenerator.new(false, ["html"], ["custom_report.html"], "/test_output", false, nil)
          reporter_options = generator.generate_reporter_options

          expect(reporter_options).to start_with([
                                                   "--report html",
                                                   "--output /test_output/custom_report.html"
                                                 ])
        end

        it "generates options for a custom json-compilation-database file with default file name" do
          generator = Scan::XCPrettyReporterOptionsGenerator.new(false, ["json-compilation-database"], nil, "/test_output", false, nil)
          reporter_options = generator.generate_reporter_options

          expect(reporter_options).to start_with([
                                                   "--report json-compilation-database",
                                                   "--output /test_output/report.json-compilation-database"
                                                 ])
        end

        it "generates options for a custom json-compilation-database file with a custom file name" do
          generator = Scan::XCPrettyReporterOptionsGenerator.new(false, ["json-compilation-database"], ["custom_report.json"], "/test_output", false, "")
          reporter_options = generator.generate_reporter_options

          expect(reporter_options).to start_with([
                                                   "--report json-compilation-database",
                                                   "--output /test_output/custom_report.json"
                                                 ])
        end

        it "generates options for a custom json-compilation-database file with a clang naming convention" do
          generator = Scan::XCPrettyReporterOptionsGenerator.new(false, ["json-compilation-database"], ["ignore_custom_name_here.json"], "/test_output", true, "")
          reporter_options = generator.generate_reporter_options

          expect(reporter_options).to include("--report json-compilation-database")
          expect(reporter_options).to include("--output /test_output/compile_commands.json")

          expect(reporter_options).to start_with([
                                                   "--report json-compilation-database",
                                                   "--output /test_output/compile_commands.json"
                                                 ])
        end

        it "generates options for a multiple reports with default file names" do
          generator = Scan::XCPrettyReporterOptionsGenerator.new(false, ["html", "junit"], nil, "/test_output", true, "")
          reporter_options = generator.generate_reporter_options

          expect(reporter_options).to start_with([
                                                   "--report html",
                                                   "--output /test_output/report.html",
                                                   "--report junit",
                                                   "--output /test_output/report.junit"
                                                 ])
        end

        it "generates options for a multiple reports with custom file names" do
          generator = Scan::XCPrettyReporterOptionsGenerator.new(false, ["html", "junit"], ["custom_report.html", "junit.xml"], "/test_output", true, "")
          reporter_options = generator.generate_reporter_options

          expect(reporter_options).to start_with([
                                                   "--report html",
                                                   "--output /test_output/custom_report.html",
                                                   "--report junit",
                                                   "--output /test_output/junit.xml"
                                                 ])
        end
      end

      describe "xcpretty format options generation" do
        it "generates options to use xcpretty's `test` format option" do
          generator = Scan::XCPrettyReporterOptionsGenerator.new(false, "html", "report.html", "/test_output", false, "--test")
          reporter_options = generator.generate_xcpretty_args_options

          expect(reporter_options).to end_with("--test")
        end

        it "generates options to use xcpretty's `simple` format option" do
          generator = Scan::XCPrettyReporterOptionsGenerator.new(false, "html", "report.html", "/test_output", false, "--simple")
          reporter_options = generator.generate_xcpretty_args_options

          expect(reporter_options).to end_with("--simple")
        end

        it "generates options to use xcpretty's `tap` format option and ASCII format" do
          generator = Scan::XCPrettyReporterOptionsGenerator.new(false, "html", "report.html", "/test_output", false, "--tap --no-utf")
          reporter_options = generator.generate_xcpretty_args_options

          expect(reporter_options).to end_with("--tap --no-utf")
        end

        it "generates options to use xcpretty's `knock` format option and color format" do
          generator = Scan::XCPrettyReporterOptionsGenerator.new(false, "html", "report.html", "/test_output", false, "--knock --color")
          reporter_options = generator.generate_xcpretty_args_options

          expect(reporter_options).to end_with("--knock --color")
        end

        it "generates valid options when no xcpretty arguments specified" do
          generator = Scan::XCPrettyReporterOptionsGenerator.new(false, "html", "report.html", "/test_output", false, nil)
          reporter_options = generator.generate_xcpretty_args_options

          expect(reporter_options).to be_nil
        end
      end

      context "generator created from Scan.config" do
        it "generates options for a single reports while using custom_report_file_name" do
          options = {
            project: "./scan/examples/standard/app.xcodeproj",
            output_types: "junit,html",
            output_files: "junit.xml",
            output_directory: "/test_output"
          }

          fake_out_simulator_detection
          fake_out_build_settings(SCAN_BUILD_SETTINGS)
          Scan.config = FastlaneCore::Configuration.create(Scan::Options.available_options, options)
          Scan.cache[:temp_junit_report] = nil

          expect(FastlaneCore::UI).to receive(:important).with("WARNING: output_types and output_files do not have the same number of items. Default values will be substituted as needed.")

          reporter_options = Scan::XCPrettyReporterOptionsGenerator.generate_from_scan_config.generate_reporter_options
          expect(reporter_options).to eq([
                                           "--report junit",
                                           "--output /test_output/junit.xml",
                                           "--report html",
                                           "--output /test_output/report.html",
                                           "--report junit",
                                           "--output #{Scan.cache[:temp_junit_report].shellescape}"
                                         ])
        end
      end
    end
  end
end

# frozen_string_literal: true

require 'spec_helper'
require 'tmpdir'
require_relative '../../tasks/docker'

describe 'provision::docker' do
  let(:container) { 'abc12345' }
  let(:commands) { [] }

  before(:each) do
    allow(self).to receive(:docker_exec) do |_container, command|
      commands << command
      ''
    end
    allow(self).to receive(:warn)
  end

  def first_index(pattern)
    commands.index { |c| c.match?(pattern) }
  end

  describe 'install_ssh_components' do
    {
      'ubuntu' => '22.04',
      'debian' => '12',
      'rockylinux' => '9',
    }.each do |distro, version|
      it "waits for systemd on #{distro} before installing packages" do
        install_ssh_components(distro, version, container)
        wait = first_index(%r{is-system-running})
        install = first_index(%r{(apt-get update|dnf install)})
        expect(wait).not_to be_nil
        expect(wait).to be < install
      end
    end

    it 'does not wait for systemd on EL 6, which has none' do
      install_ssh_components('centos', '6', container)
      expect(first_index(%r{is-system-running})).to be_nil
    end
  end

  describe 'wait_for_systemd' do
    subject(:script) do
      wait_for_systemd(container)
      commands.first[%r{\Abash -c '(.*)'\z}, 1]
    end

    it 'checks PID 1 by name, so the path of the systemd binary does not matter' do
      expect(script).to include('"$(cat /proc/1/comm)" == systemd')
    end

    it 'compares the count as a number, since > inside [[ ]] compares strings' do
      expect(script).to include('$count -gt 20').and include('$count -lt 600')
      expect(script).not_to match(%r{\$count [<>] })
    end

    it 'polls at least 20 times once systemd is running, which a string compare cut to 3' do
      skip 'bash is not on this machine' unless system('command -v bash >/dev/null 2>&1')

      # The loop alone, without the PID 1 guard, against a systemctl that says running.
      loop_only = script.sub(%r{\Aif .*?; then }, '').sub(%r{ ; fi\z}, '')
      Dir.mktmpdir('docker_spec') do |dir|
        File.write(File.join(dir, 'systemctl'), "#!/bin/sh\necho running\n")
        File.chmod(0o755, File.join(dir, 'systemctl'))
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        expect(system({ 'PATH' => "#{dir}:#{ENV.fetch('PATH')}" }, 'bash', '-c', loop_only)).to be(true)
        expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).to be >= 2.0
      end
    end
  end
end

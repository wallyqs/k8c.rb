# frozen_string_literal: true

Gem::Specification.new do |spec|
  spec.name = "k8c"
  spec.version = "0.1.0"
  spec.summary = "Kubernetes client runtime in Ruby"
  spec.description = "client-go's behavior compiled into pure Ruby."
  spec.authors = ["Waldemar Quevedo"]
  spec.license = "Apache-2.0"
  spec.homepage = "https://github.com/wallyqs/k8c.dev"
  spec.bindir = "bin"
  spec.executables = ["k8c-kubectl"] if File.file?("bin/k8c-kubectl")
  spec.files = Dir["lib/**/*.rb", "bin/k8c-kubectl", "LICENSE", "NOTICE", "LICENSES/*.txt", "README.md", "assets/logo-rb.webp", "k8cir-*.json"].sort
  spec.require_paths = ["lib"]
  spec.required_ruby_version = ">= 3.2"
  spec.metadata["rubygems_mfa_required"] = "true"
end

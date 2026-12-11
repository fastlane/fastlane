require 'json'

module Fastlane
  class JSONReturnValueProcessor
    def prepare_object(return_value: nil, return_value_type: nil)
      return_value = binary_to_utf8(return_value)

      case return_value_type
      when nil
        UI.verbose("return_value_type is nil value: #{return_value}")
        return process_value_as_string(return_value: return_value)
      when :string
        return process_value_as_string(return_value: return_value)
      when :int
        return process_value_as_int(return_value: return_value)
      when :bool
        return process_value_as_bool(return_value: return_value)
      when :array_of_strings
        return process_value_as_array_of_strings(return_value: return_value)
      when :hash_of_strings
        return process_value_as_hash_of_strings(return_value: return_value)
      when :hash
        return process_value_as_hash_of_strings(return_value: return_value)
      else
        UI.verbose("Unknown return type defined: #{return_value_type} for value: #{return_value}")
        return process_value_as_string(return_value: return_value)
      end
    end

    def process_value_as_string(return_value: nil)
      if return_value.nil?
        return_value = ""
      end

      return_value
    end

    def process_value_as_array_of_strings(return_value: nil)
      if return_value.nil?
        return_value = []
      end

      return JSON.generate(return_value)
    end

    def process_value_as_hash_of_strings(return_value: nil)
      if return_value.nil?
        return_value = {}
      end

      return JSON.generate(return_value)
    end

    def process_value_as_bool(return_value: nil)
      if return_value.nil?
        return_value = false
      end

      return JSON.generate(return_value.to_s)
    end

    def process_value_as_int(return_value: nil)
      if return_value.nil?
        return_value = 0
      end

      return JSON.generate(return_value.to_s)
    end

    private

    # json 3 refuses binary strings, which HTTP response bodies are
    def binary_to_utf8(value)
      case value
      when String
        value.encoding == Encoding::BINARY ? value.dup.force_encoding(Encoding::UTF_8) : value
      when Array
        value.map { |element| binary_to_utf8(element) }
      when Hash
        value.to_h { |key, element| [binary_to_utf8(key), binary_to_utf8(element)] }
      else
        value
      end
    end
  end
end

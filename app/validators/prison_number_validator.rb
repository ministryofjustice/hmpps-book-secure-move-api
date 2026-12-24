class PrisonNumberValidator < ActiveModel::EachValidator
  # Whitespace, colons and values made up only of dots are not safe to use in the address of a request to another service
  INVALID_FORMAT = /[[:space:]:]|\A\.+\z/

  def validate_each(record, attribute, value)
    return if value.blank?

    if value.match?(INVALID_FORMAT)
      record.errors.add(attribute, options[:message] || 'is not a valid prison number')
    end
  end
end

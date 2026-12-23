require 'spec_helper'

RSpec.describe 'public_body/_body_listing_single' do
  let(:public_body) do
    FactoryBot.create(:public_body, :with_note, note_body: note)
  end

  before do
    render partial: 'public_body/body_listing_single',
           locals: { public_body: public_body }
  end

  context 'when the notes contain an apostrophe' do
    let(:note) { "<p>The body's notes</p>" }

    it 'escapes it once' do
      expect(rendered).to have_text("The body's notes")
    end
  end

  context 'when the notes contain escaped HTML' do
    let(:note) { '<p>&lt;script&gt;alert(1)</p>' }

    it 'does not render it as HTML' do
      expect(rendered).to have_text('<script>alert(1)')
      expect(rendered).to have_no_css('script', visible: :all)
    end
  end
end

class DocumentsController < ApplicationController
  before_action :set_parent, only: [:new, :create]
  before_action :set_document, only: [:show, :edit, :update, :destroy, :move, :assign, :download]

  def show
  end

  def new
    @document = build_document
  end

  def create
    @document = build_document(document_params)

    if @document.save
      redirect_to parent_path, notice: "Document toegevoegd"
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    update_params = document_params
    # Clear folder_id when moving to a different dossier
    # But not if the document is in a folder and we're just keeping it in the same dossier
    current_dossier_id = @document.folder&.dossier_id || @document.dossier_id
    if update_params[:dossier_id].present? && update_params[:dossier_id].to_i != current_dossier_id
      update_params = update_params.merge(folder_id: nil)
    elsif @document.folder_id.present?
      # Keep the folder_id if we're not moving to a different dossier
      update_params = update_params.except(:dossier_id)
    end

    if @document.update(update_params)
      respond_to do |format|
        format.turbo_stream do
          render turbo_stream: [
            turbo_stream.replace("document-breadcrumb", partial: "documents/breadcrumb", locals: { document: @document }),
            turbo_stream.update("document-save-status", "Opgeslagen #{Time.current.strftime("%H:%M:%S")}")
          ]
        end
        format.html { redirect_to parent_path(@document), notice: "Document bijgewerkt" }
      end
    else
      respond_to do |format|
        format.turbo_stream do
          render turbo_stream: turbo_stream.update("document-save-status", "Opslaan mislukt: #{@document.errors.full_messages.to_sentence}"), status: :unprocessable_entity
        end
        format.html { render :edit, status: :unprocessable_entity }
      end
    end
  end

  def destroy
    dossier = @document.folder&.dossier || @document.dossier
    @document.destroy!

    redirect_to params[:redirect_to] || dossier || filter_inbox_action_items_path, notice: "Document verwijderd"
  end

  def move
    if params[:folder_id].present?
      @document.update(folder_id: params[:folder_id], dossier_id: nil)
    elsif params[:dossier_id].present?
      @document.update(dossier_id: params[:dossier_id], folder_id: nil)
    end

    head :ok
  end

  def assign
    @document.update(dossier_id: params[:dossier_id], folder_id: nil)
    redirect_to params[:redirect_to] || filter_inbox_action_items_path, notice: "Document toegewezen aan dossier"
  end

  def download
    if @document.file.attached?
      extension = File.extname(@document.file.filename.to_s)
      filename = @document.name.end_with?(extension) ? @document.name : "#{@document.name}#{extension}"

      # Rails' proxy-controller streamt chunked uit S3 met nette headers.
      # Voorkomt dat we het hele bestand eerst in memory laden (zoals het oude
      # send_data pad), en vermijdt de Content-Disposition-mismatch die
      # Chrome lieten hangen op een signed Hetzner redirect.
      redirect_to rails_storage_proxy_url(@document.file, disposition: "attachment", filename: filename)
    else
      redirect_to @document, alert: "Geen bestand beschikbaar"
    end
  end

  private

  def set_parent
    if params[:dossier_id]
      @dossier = Dossier.find(params[:dossier_id])
    elsif params[:folder_id]
      @folder = Folder.find(params[:folder_id])
    end
  end

  def set_document
    @document = Document.find(params[:id])
  end

  def build_document(attrs = {})
    if @dossier
      @dossier.documents.build(attrs)
    else
      @folder.documents.build(attrs)
    end
  end

  def parent_path(doc = @document)
    doc.folder&.dossier || doc.dossier
  end

  def document_params
    params.require(:document).permit(:name, :file, :occurred_at, :tag_list, :remarks, :dossier_id)
  end
end

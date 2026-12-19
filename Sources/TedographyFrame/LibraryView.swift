import FrameCore
import SwiftUI

struct LibraryView: View {
  let model: FrameModel
  @State private var selection: URL?
  @State private var renaming: ShowPackage?
  @State private var deleting: ShowPackage?
  @State private var newName = ""

  private var selected: ShowPackage? { model.shows.first { $0.url == selection } }

  var body: some View {
    Group {
      if model.shows.isEmpty {
        ContentUnavailableView {
          Label("No Shows Yet", systemImage: "photo.on.rectangle.angled")
        } description: {
          Text("Open a show to add it here.")
        } actions: {
          Button("Open Show…") { model.chooseShow() }
        }
      } else {
        List(model.shows, id: \.url, selection: $selection) { package in
          VStack(alignment: .leading, spacing: 2) {
            Text(package.show.name).font(.headline)
            Text(summary(package.show)).font(.subheadline).foregroundStyle(.secondary)
          }
          .padding(.vertical, 4)
        }
        .contextMenu(forSelectionType: URL.self) { urls in
          if let package = model.shows.first(where: { urls.contains($0.url) }) {
            Button("Play") { model.play(package) }
            Button("Rename…") { startRenaming(package) }
            Button("Delete…") { deleting = package }
          }
        } primaryAction: { urls in
          if let package = model.shows.first(where: { urls.contains($0.url) }) { model.play(package) }
        }
      }
    }
    .safeAreaInset(edge: .bottom) {
      if let display = model.player.waitingForDisplay {
        Text("“\(model.player.package?.show.name ?? "")” will continue when \(display) is connected again.")
          .font(.callout)
          .foregroundStyle(.secondary)
          .padding(10)
      }
    }
    .frame(minWidth: 420, minHeight: 280)
    .toolbar {
      Button("Play", systemImage: "play.fill") { selected.map(model.play) }.disabled(selected == nil)
      Button("Rename", systemImage: "pencil") { selected.map(startRenaming) }.disabled(selected == nil)
      Button("Delete", systemImage: "trash") { deleting = selected }.disabled(selected == nil)
      Button("Open Show…", systemImage: "plus") { model.chooseShow() }
    }
    .alert("Rename Show", isPresented: present($renaming), presenting: renaming) { package in
      TextField("Name", text: $newName)
      Button("Rename") { model.rename(package, to: newName) }
      Button("Cancel", role: .cancel) {}
    }
    .alert("Delete “\(deleting?.show.name ?? "")”?", isPresented: present($deleting), presenting: deleting) { package in
      Button("Delete", role: .destructive) { model.delete(package) }
      Button("Cancel", role: .cancel) {}
    } message: { _ in
      Text("This deletes the app’s copy of the show. Your photos in Tedography aren’t affected.")
    }
  }

  private func startRenaming(_ package: ShowPackage) {
    newName = package.show.name
    renaming = package
  }

  private func present(_ package: Binding<ShowPackage?>) -> Binding<Bool> {
    Binding(get: { package.wrappedValue != nil }, set: { if !$0 { package.wrappedValue = nil } })
  }

  private func summary(_ show: Show) -> String {
    var parts = [show.photos.count == 1 ? "1 photo" : "\(show.photos.count) photos", "\(timeLabel(show.settings.secondsPerPhoto)) each"]
    if show.settings.shuffle { parts.append("shuffled") }
    if !show.settings.loop { parts.append("plays once") }
    return parts.joined(separator: " · ")
  }
}

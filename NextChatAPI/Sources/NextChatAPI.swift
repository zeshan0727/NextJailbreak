import SwiftUI
import UniformTypeIdentifiers
import UIKit

@main struct NextChatAPIApp:App {
    @StateObject private var model=ChatModel()
    var body: some Scene {
        WindowGroup { RootView().environmentObject(model) }
    }
}
private let accent=Color(red:0.17,green:0.57,blue:0.67)
struct RootView:View {
    @EnvironmentObject var model:ChatModel
    @State private var tab=0
    var body:some View {
        TabView(selection:$tab) {
            NavigationStack { ChatView() }.tabItem {Label("Chat",systemImage:"bubble.left.and.bubble.right")}.tag(0)
            NavigationStack { ProjectsView(openChat:{tab=0}) }.tabItem {Label("Projects",systemImage:"folder")}.tag(1)
            NavigationStack { SettingsView() }.tabItem {Label("Settings",systemImage:"gearshape")}.tag(2)
        }
        .tint(accent)
        .alert("Next Chat API",isPresented:Binding(get:{!model.error.isEmpty},set:{if !$0 {model.error=""}})) {Button("OK",role:.cancel){model.error=""}} message:{Text(model.error)}
    }
}
struct ChatView:View {
    @EnvironmentObject var model:ChatModel
    @State private var text=""
    @State private var importing=false
    @State private var review:Proposal?
    @FocusState private var focus:Bool
    var body:some View {
        VStack(spacing:0) {
            HStack(spacing:10) {
                VStack(alignment:.leading,spacing:3) {
                    Text(model.current?.project ?? "Personal").font(.caption).foregroundStyle(.secondary)
                    Text(model.prefs.model).font(.system(.subheadline,design:.monospaced)).lineLimit(1)
                }
                Spacer()
                Button {
                    model.prefs.useWork.toggle()
                } label: {
                    Label("Work",systemImage:"hammer").font(.caption.weight(.semibold)).padding(9)
                        .background(model.prefs.useWork ? accent.opacity(0.2) : Color.secondary.opacity(0.10),in:Capsule())
                }.buttonStyle(.plain).disabled(model.running)
                Button {model.prefs.useWeb.toggle()} label:{
                    Image(systemName:"globe").font(.subheadline.weight(.semibold)).padding(9)
                        .background(model.prefs.useWeb ? accent.opacity(0.2) : Color.secondary.opacity(0.10),in:Circle())
                }.buttonStyle(.plain).disabled(model.running).accessibilityLabel(model.prefs.useWeb ? "Disable web search" : "Enable web search")
            }.padding(.horizontal,16).padding(.vertical,10)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:20) {
                        if model.current?.messages.isEmpty != false {
                            VStack(alignment:.leading,spacing:14) {
                                Image(systemName:"sparkle.magnifyingglass").font(.system(size:35,weight:.light)).foregroundStyle(accent)
                                Text("What are we working on?").font(.system(size:29,weight:.semibold))
                                Text("Ask a question, draft something, or turn on Work to inspect your GitHub project.").font(.subheadline).foregroundStyle(.secondary)
                                if !model.hasAPI {Label("Add your OpenAI API key in Settings.",systemImage:"key").font(.footnote).foregroundStyle(accent)}
                            }.frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,35)
                        }
                        ForEach(model.current?.messages ?? []) { msg in MessageRow(message:msg).id(msg.id) }
                        if model.running {
                            HStack(spacing:12){ProgressView();Text(model.status).font(.subheadline).foregroundStyle(.secondary)}
                                .frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,8)
                        }
                        ForEach(model.proposals) { p in
                            VStack(alignment:.leading,spacing:10) {
                                Label(p.kind == .file ? "File change ready for review" : "Workflow ready for review",systemImage:"exclamationmark.shield").font(.subheadline.weight(.semibold))
                                Text(p.repo+" · "+p.branch).font(.caption).foregroundStyle(.secondary)
                                Text(p.path).font(.system(.caption,design:.monospaced)).textSelection(.enabled)
                                HStack {
                                    Button("Review"){review=p}.buttonStyle(.borderedProminent)
                                    Button("Dismiss",role:.destructive){model.dismiss(p)}.buttonStyle(.bordered)
                                }.disabled(model.running)
                            }.padding(14).frame(maxWidth:.infinity,alignment:.leading).background(accent.opacity(0.09),in:RoundedRectangle(cornerRadius:16))
                        }
                        ForEach(model.offers) { artifact in
                            ArtifactCard(artifact:artifact)
                        }
                        if !model.downloaded.isEmpty {
                            NavigationLink { DownloadsView() } label:{ Label("Open downloads",systemImage:"tray.and.arrow.down").font(.subheadline) }
                        }
                        Color.clear.frame(height:1).id("bottom")
                    }.padding(16)
                }.scrollDismissesKeyboard(.interactively)
                .onChange(of:model.current?.messages.count ?? 0){_ in withAnimation {proxy.scrollTo("bottom",anchor:.bottom)}}
                .onChange(of:model.running){_ in withAnimation {proxy.scrollTo("bottom",anchor:.bottom)}}
                .onChange(of:model.selected){_ in text="";proxy.scrollTo("bottom",anchor:.bottom)}
            }
            if !model.running && !model.status.isEmpty {
                Text(model.status).font(.caption2).foregroundStyle(.secondary).lineLimit(2).frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,16)
            }
            VStack(alignment:.leading,spacing:8) {
                if !model.attachedName.isEmpty {
                    HStack{Label(model.attachedName,systemImage:"doc.text").font(.caption).lineLimit(1);Spacer();Button{model.clearAttachment()}label:{Image(systemName:"xmark.circle.fill")}}.padding(.horizontal,8)
                }
                TextField("Message Next Chat…",text:$text,axis:.vertical)
                    .lineLimit(1...6).focused($focus).font(.body)
                HStack{
                    Button{importing=true}label:{Image(systemName:"paperclip").font(.title3).frame(width:36,height:36)}.disabled(model.running)
                    Spacer()
                    if model.running {
                        Button{model.stop()}label:{Image(systemName:"stop.fill").foregroundStyle(.white).frame(width:37,height:37).background(accent,in:Circle())}.accessibilityLabel("Stop request")
                    } else {
                        Button{let message=text;model.send(message);if model.running {text="";focus=false}}label:{
                            Image(systemName:"arrow.up").font(.headline).foregroundStyle(.white).frame(width:37,height:37).background(accent,in:Circle())
                        }.disabled(text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && model.attachedName.isEmpty).accessibilityLabel("Send message")
                    }
                }
            }.padding(12).background(Color(uiColor:.secondarySystemBackground),in:RoundedRectangle(cornerRadius:21)).padding(.horizontal,12).padding(.vertical,8)
        }
        .navigationTitle(model.current?.title ?? "Next Chat")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement:.navigationBarTrailing){Button{model.newChat(project:model.current?.project ?? "Personal")} label:{Image(systemName:"square.and.pencil")}.disabled(model.running).accessibilityLabel("New conversation")}
        }
        .fileImporter(isPresented:$importing,allowedContentTypes:[.plainText,.sourceCode,.commaSeparatedText,.json,.text],allowsMultipleSelection:false){result in
            switch result {case .success(let urls):if let u=urls.first {model.attach(u)};case .failure(let error):model.error=error.localizedDescription}
        }
        .sheet(item:$review){p in ProposalReview(proposal:p)}
    }
}
struct MessageRow:View {
    let message:ChatMessage
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            if message.role != "user" {
                HStack(spacing:6){Image(systemName:"sparkle").foregroundStyle(accent);Text("Next Chat").font(.caption.weight(.semibold))}
                Text((try? AttributedString(markdown:message.text,options:.init(interpretedSyntax:.inlineOnlyPreservingWhitespace))) ?? AttributedString(message.text)).font(.body).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
                HStack(spacing:18) {
                    Button{UIPasteboard.general.string=message.text}label:{Image(systemName:"doc.on.doc")}
                    ShareLink(item:message.text){Image(systemName:"square.and.arrow.up")}
                }.font(.caption).foregroundStyle(.secondary)
            } else {
                HStack(alignment:.top){
                    Spacer(minLength:24)
                    Text(message.text).font(.body).textSelection(.enabled).padding(13).background(accent.opacity(0.13),in:RoundedRectangle(cornerRadius:17))
                }
            }
        }
    }
}
struct ProjectsView:View {
    @EnvironmentObject var model:ChatModel
    let openChat:()->Void
    @State private var search=""
    @State private var project=""
    @State private var editing:Conversation?
    @State private var title=""
    @State private var group=""
    @State private var newProject=false
    var filtered:[Conversation] { model.chats.filter{search.isEmpty || ($0.title+" "+$0.project).localizedCaseInsensitiveContains(search)}.sorted{$0.date>$1.date} }
    var body:some View {
        List {
            Section {
                NavigationLink { DownloadsView() } label:{Label("GitHub builds & downloads",systemImage:"tray.and.arrow.down")}
                if !model.legacyLinks.isEmpty {
                    NavigationLink { LegacyArchiveView() } label:{Label("Original saved conversations",systemImage:"archivebox")}
                }
            }
            ForEach(Array(Set(filtered.map{$0.project})).sorted(),id:\.self){name in
                Section(name) {
                    ForEach(filtered.filter{$0.project==name}){c in
                        Button{model.select(c.id);openChat()}label:{
                            HStack{Image(systemName:"bubble.left").foregroundStyle(accent);VStack(alignment:.leading){Text(c.title).foregroundStyle(.primary).lineLimit(1);Text(c.date,style:.relative).font(.caption).foregroundStyle(.secondary)};Spacer();if c.id==model.selected {Image(systemName:"checkmark").foregroundStyle(accent)}}
                        }.disabled(model.running)
                        .swipeActions(edge:.trailing,allowsFullSwipe:false){Button("Delete",role:.destructive){model.remove(c.id)}.disabled(model.running);Button("Edit"){title=c.title;group=c.project;editing=c}.tint(accent)}
                    }
                }
            }
        }.searchable(text:$search).navigationTitle("Projects")
        .toolbar {ToolbarItem(placement:.navigationBarTrailing){Button{project="";newProject=true}label:{Image(systemName:"folder.badge.plus")}.disabled(model.running)}}
        .alert("New project",isPresented:$newProject){TextField("Project name",text:$project);Button("Create"){model.newChat(project:project);openChat()};Button("Cancel",role:.cancel){}}
        .sheet(item:$editing){c in
            NavigationStack{
                Form{TextField("Conversation title",text:$title);TextField("Project",text:$group)}
                    .navigationTitle("Edit conversation").toolbar{ToolbarItem(placement:.confirmationAction){Button("Save"){model.rename(c.id,title:title,project:group);editing=nil}};ToolbarItem(placement:.cancellationAction){Button("Cancel"){editing=nil}}}
            }
        }
    }
}
struct SettingsView:View {
    @EnvironmentObject var model:ChatModel
    @State private var api=""
    @State private var git=""
    @State private var testing=false
    @State private var saved=""
    @State private var historyPicker=false
    var body:some View {
        Form {
            Section("OpenAI API") {
                SecureField(model.hasAPI ? "Saved key · enter replacement" : "API key",text:$api).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Save OpenAI key"){save(api,name:"openai");api=""}.disabled(api.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                if model.hasAPI {Button("Remove OpenAI key",role:.destructive){save("",name:"openai")}}
                Button("Test API connection"){testing=true;Task{await model.testAPI();testing=false}}.disabled(testing || !model.hasAPI)
                TextField("Model ID",text:$model.prefs.model).textInputAutocapitalization(.never).autocorrectionDisabled()
                HStack{Text("Presets");Spacer();Menu("Select"){Button("GPT-6.2 Sol"){model.prefs.model="gpt-6.2-sol"};Button("GPT-6.3 Astra"){model.prefs.model="gpt-6.3-astra"};Button("GPT-6 Luna"){model.prefs.model="gpt-6-luna"}}}
                Picker("Reasoning",selection:$model.prefs.effort){Text("Model default").tag("default");Text("Low").tag("low");Text("Medium").tag("medium");Text("High").tag("high")}
                Picker("Maximum output",selection:$model.prefs.maxOutput){Text("2,048 tokens").tag(2048);Text("4,096 tokens").tag(4096);Text("8,192 tokens").tag(8192);Text("16,384 tokens").tag(16384)}
                Text("Separate API billing. Higher reasoning and tool calls can increase usage. No automatic ChatGPT history import.").font(.caption).foregroundStyle(.secondary)
            }
            Section("GitHub Work") {
                SecureField(model.hasGit ? "Saved token · enter replacement" : "Fine-grained token",text:$git).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Save GitHub token"){save(git,name:"github");git=""}.disabled(git.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                if model.hasGit {Button("Remove GitHub token",role:.destructive){save("",name:"github")}}
                TextField("owner/repository",text:$model.prefs.repository).textInputAutocapitalization(.never).autocorrectionDisabled()
                TextField("Write / development branch",text:$model.prefs.branch).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Test repository connection"){testing=true;Task{await model.testGit();testing=false}}.disabled(testing || !model.hasGit)
                Toggle("Enable Work tools",isOn:$model.prefs.useWork)
                Toggle("Enable web search",isOn:$model.prefs.useWeb)
                Text("Use an expiring token limited to the selected repository. Work can read builds, files and artifacts across all branches of this repository. File writes and workflow dispatch remain scoped to the selected development branch and require review. Writes to main/master are blocked.").font(.caption).foregroundStyle(.secondary)
            }
            Section("History migration") {
                Button {historyPicker=true} label:{Label("Import ChatGPT history",systemImage:"square.and.arrow.down")}
                Button {model.exportHistory()} label:{Label("Export local conversation backup",systemImage:"square.and.arrow.up")}
                if let url=model.exportURL{ShareLink(item:url){Label("Save or share prepared backup",systemImage:"doc")}}
                if !model.importSummary.isEmpty{Text(model.importSummary).font(.caption).foregroundStyle(.secondary)}
                Text("Extract your ChatGPT data export in Files, select conversations.json or every conversations-*.json file. Existing local conversations are preserved; duplicate imports are skipped. Imported text stays on this device until you continue a chat. Media, old generated files and alternate regeneration branches are not included.").font(.caption).foregroundStyle(.secondary)
                if !model.legacyLinks.isEmpty{NavigationLink{LegacyArchiveView()}label:{Label("Original saved links",systemImage:"archivebox")}}
            }
            Section("Usage on this device") {
                LabeledContent("Input tokens",value:model.inputTokens.formatted())
                LabeledContent("Output tokens",value:model.outputTokens.formatted())
                Text("Recorded from completed API responses. This is not your account balance or a precise cost estimate.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Status"){if testing {ProgressView()};if !saved.isEmpty {Text(saved)};Text(model.status.isEmpty ? "No connection test yet.":model.status)}
            Section("About"){LabeledContent("Version",value:"1.0.0 · Build 25");Text("Native API client · iOS 16+").foregroundStyle(.secondary);Text("Keys are stored in the device Keychain. Conversation history is local. OpenAI requests use api.openai.com and GitHub requests use api.github.com over HTTPS.").font(.caption).foregroundStyle(.secondary)}
        }.navigationTitle("Settings").disabled(model.running)
        .fileImporter(isPresented:$historyPicker,allowedContentTypes:[.json],allowsMultipleSelection:true){ result in
            switch result{case .success(let urls):model.importHistory(urls);case .failure(let error):model.error=error.localizedDescription}
        }
    }
    func save(_ value:String,name:String){
        let ok=Vault.save(value.trimmingCharacters(in:.whitespacesAndNewlines),name:name)
        saved=ok ? "Keychain updated.":"Unable to update Keychain."
        model.objectWillChange.send()
    }
}
struct ProposalReview:View {
    @EnvironmentObject var model:ChatModel
    @Environment(\.dismiss) var dismiss
    let proposal:Proposal
    @State private var confirm=false
    var body:some View {
        NavigationStack{
            List{
                Section("Target"){LabeledContent("Repository",value:proposal.repo);LabeledContent("Branch",value:proposal.branch);LabeledContent("Path",value:proposal.path);Text(proposal.message)}
                if proposal.kind == .file {
                    Section("Complete proposed file") {Text(proposal.content).font(.system(.caption,design:.monospaced)).textSelection(.enabled)}
                    Section{Text("Confirming replaces or creates this exact file. Review the entire file. Existing file updates use the original blob SHA to prevent overwriting concurrent edits.").font(.footnote).foregroundStyle(.secondary)}
                } else {Section{Text("Confirming requests execution of this workflow on the selected branch. It does not prove the workflow or build succeeded.")}}
                Section{Button("Approve action",role:.destructive){confirm=true}.disabled(model.running)}
            }.navigationTitle("Review GitHub action").navigationBarTitleDisplayMode(.inline)
            .toolbar{ToolbarItem(placement:.cancellationAction){Button("Close"){dismiss()}}}
            .confirmationDialog("Apply this exact GitHub action?",isPresented:$confirm,titleVisibility:.visible){Button("Approve and send",role:.destructive){model.approve(proposal);dismiss()};Button("Cancel",role:.cancel){}}
        }
    }
}

struct ArtifactCard:View {
    @EnvironmentObject var model:ChatModel
    let artifact:ArtifactOffer
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            Label(artifact.name,systemImage:"shippingbox").font(.subheadline.weight(.semibold))
            Text("Run "+artifact.runID+" · "+ByteCountFormatter.string(fromByteCount:artifact.bytes,countStyle:.file)).font(.caption).foregroundStyle(.secondary)
            HStack{
                Button{model.download(artifact)}label:{Label("Download",systemImage:"arrow.down.circle")}.buttonStyle(.borderedProminent).disabled(model.running)
                Button{UIPasteboard.general.string=artifact.url}label:{Label("Copy link",systemImage:"link")}.buttonStyle(.bordered)
                ShareLink(item:artifact.url){Image(systemName:"square.and.arrow.up")}
            }
        }.padding(12).frame(maxWidth:.infinity,alignment:.leading).background(Color(uiColor:.secondarySystemBackground),in:RoundedRectangle(cornerRadius:12))
    }
}
struct DownloadsView:View {
    @EnvironmentObject var model:ChatModel
    @State private var run=""
    var body:some View {
        List {
            Section("Find build by run ID"){
                TextField("GitHub Actions run ID",text:$run).keyboardType(.numberPad)
                Button("Check build"){model.inspectRun(run)}.disabled(model.running || run.isEmpty)
                Text("Looks up any branch of your configured repository without using OpenAI tokens.").font(.caption).foregroundStyle(.secondary)
                if !model.status.isEmpty{Text(model.status).font(.caption).foregroundStyle(.secondary)}
            }
            if !model.offers.isEmpty{
                Section("Available artifacts"){ForEach(model.offers){ArtifactCard(artifact:$0)}}
            }
            Section("On this device"){
                if model.downloaded.isEmpty {Text("No downloaded packages yet.").foregroundStyle(.secondary)}
                ForEach(model.downloaded,id:\.self){url in
                    HStack {
                        VStack(alignment:.leading,spacing:4){
                            Text(url.lastPathComponent).font(.subheadline).lineLimit(2)
                            if let size=(try? url.resourceValues(forKeys:[.fileSizeKey]))?.fileSize {Text(ByteCountFormatter.string(fromByteCount:Int64(size),countStyle:.file)).font(.caption).foregroundStyle(.secondary)}
                        }
                        Spacer()
                        ShareLink(item:url){Image(systemName:"square.and.arrow.up")}.accessibilityLabel("Share package")
                    }
                }
            }
        }.navigationTitle("Builds & downloads").onAppear{model.refreshDownloads()}
    }
}
struct LegacyArchiveView:View {
    @EnvironmentObject var model:ChatModel
    var body:some View {
        List {
            Section{
                Text("These are preserved links and titles from the previous Next Chat app. Its actual messages are in your ChatGPT account. Import your ChatGPT history to continue them natively.").font(.footnote).foregroundStyle(.secondary)
            }
            Section("Saved references"){
                if model.legacyLinks.isEmpty{Text("No original links found.")}
                ForEach(model.legacyLinks){link in
                    HStack{VStack(alignment:.leading){Text(link.title);Text(link.url.absoluteString).font(.caption).foregroundStyle(.secondary).lineLimit(1)};Spacer();Button{UIPasteboard.general.string=link.url.absoluteString}label:{Image(systemName:"doc.on.doc")}.buttonStyle(.borderless);ShareLink(item:link.url)}
                }
            }
        }.navigationTitle("Original conversations")
    }
}

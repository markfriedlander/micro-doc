//  MicroDocApp.swift — MicroDoc
//  The anti-infinite scroll: a private, offline canon of short, beautiful cards.
//
//  MASTER LEGO INDEX (single gapless sequence across files)
//  ───────────────────────────────────────────────────────
//  MicroDocApp.swift
//    1  App Entry (Scene, Antenna Start)
//  Library.swift
//    2  Card Model (Decoded Library Format)
//    3  Library Loader (Seed Pack, Installed Packs, Images)
//  ReadingState.swift
//    4  Reading State (Read Marks, Position, Atomic Persistence)
//  AppModel.swift
//    5  App Model (Navigation, Appearance, Instruments, Reading Order)
//  Theme.swift
//    6  Theme (Paper / Dark Palette, Type)
//  CardView.swift
//    7  Subject View (Cover, Story Pages, Ending, Header, Footer)
//    8  Card Image (Original, Template Diagram, Missing Slot, Full Screen)
//  ReaderView.swift
//    9  Reader (Pager, End Page, Sheets)
//   10  Source Browser (In-App Safari)
//  CanonView.swift
//   14  My Canon & Browse (Index, Category, Era, Lists)
//  PackStore.swift
//   15  Pack Format (Manifest, Stored-ZIP Reader)
//   16  Pack Store (Installed Ledger, Load, Stage, Commit)
//  ImportView.swift
//   17  Import Preview (Counts, Consent, Result)
//  CommissionView.swift
//   18  Commission a Pack (Prompt Builder, Sheet)
//  GuideView.swift
//   19  Guide (Bundled Guide.md, Simple Renderer)
//  Pages.swift
//   20  Paginator (Reflowing Pages)
//  RecallView.swift
//   21  What Do You Remember (Returning Subjects)
//  Antenna/LocalAPIServer.swift   (DEBUG only)
//   11  The Antenna (Class, Token, Address)
//   12  HTTP Plumbing (Parse, Respond)
//   13  Routes (Dispatch, Handlers, Screenshot)

import SwiftUI

// ==== LEGO START: 1 App Entry (Scene, Antenna Start) ====

@main
struct MicroDocApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            ReaderView()
                .environment(model)
                .onAppear {
                    #if DEBUG
                    // The antenna lives at app level, not on a view (Thomas's lesson):
                    // it must keep working whatever screen is showing.
                    LocalAPIServer.shared.model = model
                    LocalAPIServer.shared.start()
                    #endif
                }
        }
    }
}

// ==== LEGO END: 1 App Entry (Scene, Antenna Start) ====

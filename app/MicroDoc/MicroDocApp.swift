//  MicroDocApp.swift — MicroDoc
//  The anti-infinite scroll: a private, offline canon of short, beautiful cards.
//
//  MASTER LEGO INDEX (single gapless sequence across files)
//  ───────────────────────────────────────────────────────
//  MicroDocApp.swift
//    1  App Entry (Scene)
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
//  LinksView.swift
//   22  Sources & Links (Read, Watch, Listen, See)
//  Shared/Palette.swift           (app and widget)
//   23  Palette (Paper / Dark, Shared with the Widget)
//  Shared/WidgetShelf.swift       (app and widget)
//   24  Widget Shelf (Shared Folder, Picture List, Card Link)
//  WidgetPublisher.swift
//   25  Widget Publisher (Which Pictures, Small Copies)
//  MicroDocWidget/PictureWidget.swift
//   26  Picture Widget (Settings, Timeline, View)
//  Checking.swift
//   27  Quote Check (Open the Page, Look for the Words)
//   28  Corrections (Read the Answer, Prove, Apply)
//   29  Packs in the Making (Stages, Record, Second Prompt)
//  CommissionView.swift
//   30  A Pack's Own Page (Wait, Look Up, Second Opinion, Ready)
//  DirectLine.swift
//   31  Your AIs (Keychain, Sign-In, Claude Key)
//   32  The Direct Ask (A Long Question That Survives a Locked Phone)
//   33  Asking From the App (Ask, Wait, Take the Answer)
//  YourAIsView.swift
//   34  Your AIs Page (Sign In, Key, Change, Remove)
//   35  Line Drawings (SVG Text to PNG)
//   36  A Pack Written Directly (Last Choices, Reading the Cards, Building the Pack)
//   37  Browse by Drawing (Strip, Wall)
//  RatingAsk.swift
//   38  Rating Request (When to Ask)
//  Welcome.swift
//   39  Welcome (The First Card, Once)
//  BeforeSending.swift
//   40  Before Sending (What Goes Where, Asked Once)
//  (11 to 13 are not in this copy.)

import SwiftUI

// ==== LEGO START: 1 App Entry (Scene) ====

@main
struct MicroDocApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            ReaderView()
                .environment(model)
                .onAppear {
                }
        }
    }
}

// ==== LEGO END: 1 App Entry (Scene) ====

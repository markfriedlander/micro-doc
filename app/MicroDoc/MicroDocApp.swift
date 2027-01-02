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
//  Shared/PackFormat.swift        (app and preview)
//   15  Pack Format (Manifest, Stored-ZIP Reader)
//  PackStore.swift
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
//  Shared/Palette.swift           (app, widget, preview)
//   23  Palette and Type (Paper / Dark, Shared)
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
//   35  Line Drawings (SVG Text, Drawn Live)
//   36  A Pack Written Directly (Last Choices, Reading the Cards, Building the Pack)
//   37  Browse by Drawing (Strip, Wall)
//  RatingAsk.swift
//   38  Rating Request (When to Ask)
//  Welcome.swift
//   39  Welcome (The First Card, Once)
//  BeforeSending.swift
//   40  Before Sending (What Goes Where, Asked Once)
//  Combining.swift
//   41  Combining (Dated Notes, One Rule for All Devices)
//  PackOut.swift
//   42  A Pack's File, and Removing a Pack
//  CloudCopy.swift
//   43  The iCloud Copy (Off Until You Turn It On)
//  CloudView.swift
//   44  iCloud's Own Page (Switch, State, Delete)
//  MicroDocPreview/PackPreview.swift
//   45  A Pack's Preview (Title, One Drawing, How to Add It)
//  TextSize.swift
//   46  Text Size (Steps From the Device's Own, Slider)
//  Voice.swift
//   47  Voice (Speed, Hearing a Few Lines)
//  Sentences.swift
//   48  Sentences (What Is Spoken and Lit, One at a Time)
//  Listener.swift
//   49  Listener (What Is Said, Where It Is, Pages That Follow)
//   50  Listening Controls (Listen/Pause, Speed, Name, Bedtime)
//   51  Watch App (The Library on the Wrist, and Your Place in It)         MicroDocWatch/MicroDocWatchApp.swift
//   52  Watch Link (Your Marks Both Ways, Your Packs to the Watch)  WatchLink.swift
//   53  Watch Pages (Whole Sentences, Even Pages)                            MicroDocWatch/WatchPages.swift
//   54  Watch Reader (Swipes, the Crown, Cover and Pages)                    MicroDocWatch/WatchReader.swift
//   55  Swipe Drawing (The First Lesson's Pictures)                         Shared/SwipeDrawing.swift
//   56  Watch Welcome (The First Lesson, Once)                              MicroDocWatch/WatchWelcome.swift
//   57  Watch Marks (What You Read on the Watch, Until the Phone Has It)    Shared/WatchMarks.swift
//   58  Watch Phone (Sends Your Marks, Hears the Phone's)                   MicroDocWatch/WatchPhone.swift
//   59  Watch Card (What Travels to the Wrist)                             Shared/WatchCard.swift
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

// The training video, scene by scene. Each beat is [what's said, what happens on the phone].
// `p` holds the helpers in record.js: tap, scroll, type, js, point (shows the next bullet), hold.
// Edit the words freely: the pictures stretch to fit the narration.
const day = id => `#${id} .day-header`;
const tab = name => `#regularTabNav .tab-btn[onclick*="'${name}'"]`;
const section = name => `[data-logi-sec="${name}"] .logi-sec-head`;
const card = (title, text) => ({ card: [title, text] });

module.exports = [
  { ...card('<em>Hardin</em> Trips', 'A quick tour of the app'), session: 'intro', beats: [
    ['Hey everyone, it’s Erik. This is a quick tour of Hardin Trips, the app where all of our trips live.'],
    ['The first half is for everyone. After that, I’ll show you how to plan a trip of your own.'],
  ] },
  { title: 'Signing in', session: 'login', points: ['<b>Google</b>, <b>Apple</b> or <b>email</b>', 'Use the address Erik added for you', 'Not on the list? The app asks him for you'], beats: [
    ['Open the app and sign in with Google, Apple, or your own email and password.', async p => { await p.point(); await p.hold(); await p.tap('#googleSignInBtn', { press: false }); await p.hold(); await p.tap('#appleSignInBtn', { press: false }); }],
    ['Use the email address I added for you.', async p => { await p.point(); }],
    ['If it isn’t on the list yet, the app sends me a request, and opens by itself once I approve it.', async p => { await p.point(); await p.js(() => setLoginMode('waiting', 'Thanks! Your request to join was sent to Erik. This page opens by itself once you’re added.')); }],
  ] },
  { title: 'Your trips', session: 'follow', points: ['<b>In progress</b> trips come first', 'Upcoming trips show a <b>countdown</b>', 'Tap a card to open it'], beats: [
    ['Your trips show up here as cards. A trip that’s happening now comes first, and then upcoming trips, with a countdown.', async p => { await p.point(); await p.hold(2); await p.point(); }],
    ['During a trip, the app skips this screen and goes straight to that trip. Otherwise, tap any card to open it.', async p => { await p.hold(3); await p.point(); await p.tap('.trip-card', { settle: 24 }); await p.js(() => { document.querySelector('.screen.active .scroll-content').scrollTop = 0; }); }],
  ] },
  { title: 'The itinerary', session: 'follow', points: ['Days grouped by <b>place</b>', 'Local time, weather, sunrise and sunset', 'Tap a day to see its <b>plans</b>'], beats: [
    ['This is the itinerary. Days are grouped by place, with the local time, the weather, and sunrise and sunset.', async p => { await p.point(); await p.hold(); await p.scroll('#dc-d01', 90); await p.point(); }],
    ['Tap a day to open it. You’ll see the plans in order, and whether each one is booked or paid.', async p => { await p.point(); await p.tap(day('dc-d01')); await p.hold(); await p.scroll('#dc-d01', 10); }],
  ] },
  { title: 'Plans and directions', session: 'follow', points: ['Tap any plan for <b>details</b>', '<b>Maps</b> opens your favorite maps app', 'Turn its <b>reminder</b> on or off'], beats: [
    ['Tap any activity for the details. From here, you can look it up, or turn its reminder on or off.', async p => { await p.point(); await p.tap('#dc-d01 .activity-item[data-idx="2"]'); await p.hold(2); await p.tap('[data-act="bell"]', { press: false }); }],
    ['And tap Maps to get directions in Apple Maps, Google Maps, or Waze.', async p => { await p.point(); await p.tap('[data-act="maps"]'); await p.hold(3); await p.tap('.sheet-cancel'); await p.point(); }],
  ] },
  { title: 'Memories', session: 'follow', points: ['Notes, photos and videos', 'Add them to a <b>plan</b> or a whole <b>day</b>', 'Everyone on the trip sees them'], beats: [
    ['My favorite part is memories. Open a day or an activity, and tap Memories.', async p => { await p.point(); await p.tap('#dc-d01 .activity-item[data-idx="1"]'); await p.tap('[data-act="notes"]'); await p.point(); }],
    ['Write what you thought, and add photos or videos. Then save, and everyone on the trip can see it.', async p => { await p.type('#noteText', 'Still warm from the oven. Get extra cinnamon!'); await p.tap('.photo-upload-btn', { press: false }); await p.hold(); await p.tap('#saveNoteBtn'); await p.point(); }],
  ] },
  { title: 'The other tabs', session: 'tabs', points: ['<b>Overview</b>: the trip at a glance', '<b>Wishlist</b>: ideas for later', '<b>Changes</b>: who changed what'], beats: [
    ['Across the top, Overview has your flights, hotels, and memories in one place.', async p => { await p.point(); await p.tap(tab('overview')); await p.js(() => { document.querySelector('.screen.active .scroll-content').scrollTop = 0; }); }],
    ['Have an idea that isn’t on the plan yet? Put it on the Wishlist.', async p => { await p.point(); await p.tap('#wishlistTabBtn'); await p.type('#wishlistText', 'Time Out Market'); }],
    ['And Changes shows who changed what, and when.', async p => { await p.point(); await p.tap('#changesTabBtn'); }],
  ] },
  { title: 'Sharing a trip', session: 'tabs', points: ['Tap <b>Share</b> to send a link', 'They don’t need to <b>sign in</b>', 'They can look, but not change anything'], beats: [
    ['Want to show a friend? Tap Share and send them the link. They don’t need to sign in, and they can look, but not change anything.', async p => { await p.js(() => switchTripTab('itinerary', document.querySelector('#regularTabNav .tab-btn'))); await p.js(() => { document.querySelector('.screen.active .scroll-content').scrollTop = 0; }); await p.point(); await p.tap('#shareItineraryBtn'); await p.hold(); await p.point(); await p.hold(); await p.point(); }],
  ] },
  { ...card('Planning a trip', 'The rest is for anyone who plans their own trips'), session: 'intro', beats: [
    ['That’s everything you need to follow along. The rest is for planning a trip of your own.'],
  ] },
  { title: 'Create a trip', session: 'plan', points: ['Tap <b>Add New Trip</b>', 'Name, flag and <b>dates</b>', 'You get a card for every day'], beats: [
    ['On the home screen, tap Add New Trip.', async p => { await p.point(); await p.js(() => { const s = document.querySelector('.screen.active .scroll-content'); s.scrollTop = 9999; }); await p.hold(); await p.tap('=＋ Add New Trip', { settle: 14 }); await p.tap('#addTripSectionHeader'); }],
    ['Give it a name, a flag, and your dates. The app makes a card for every day, ready for you to fill in.', async p => { await p.point(); await p.type('#newTripName', 'Italy Spring 2027'); await p.js(() => { newTripEmoji.value = '🇮🇹'; }); await p.js(() => { newTripStart.value = '2027-05-10'; newTripEnd.value = '2027-05-20'; newTripEnd.dispatchEvent(new Event('change', { bubbles: true })); }); await p.hold(); await p.point(); await p.tap('=Create Trip & Generate Days', { press: false }); }],
  ] },
  { title: 'Edit a day', session: 'plan', points: ['Tap <b>Edit</b> on any day', 'Set times and booking status', 'It asks before losing changes'], beats: [
    ['On any day, tap Edit to add plans, move them around, and set the time and booking status.', async p => { await p.js(() => { goHome(); openTrip('portugal', 'itinerary'); }, 24); await p.js(() => { document.getElementById('dc-d05').classList.add('open'); document.querySelector('#dc-d05').scrollIntoView(); }); await p.point(); await p.tap('#dc-d05 .day-action-btn.edit'); await p.hold(); await p.point(); await p.js(() => { const t = document.querySelector('#quickActivityModal .act-time-input'); t.value = '10am'; t.dispatchEvent(new Event('input', { bubbles: true })); }); }],
    ['If you close it without saving, the app checks with you first.', async p => { await p.point(); await p.js(() => { requestCloseQuickActivity(); }); await p.hold(2); await p.tap('=Save@last', { settle: 16 }); }],
  ] },
  { title: 'The Booking Inbox', session: 'plan', points: ['<b>Forward</b> your confirmation emails', 'The app reads the details', 'Check it, then <b>Add to Trip</b>'], beats: [
    ['The fastest way to fill in a trip is the Booking Inbox. Forward your confirmation emails to the address you see here.', async p => { await p.js(() => { goHome(); showScreen('screen-admin'); toggleAdminSection('addTripSection'); toggleAdminSection('bookingInbox'); }, 14); await p.js(() => { document.querySelector('.screen.active .scroll-content').scrollTop = 0; }); await p.point(); await p.hold(2); await p.tap('=Inbox address', { press: false }); }],
    ['The app reads each one, and finds the trip with matching dates. Check the details, and tap Add to Trip.', async p => { await p.point(); await p.hold(2); await p.point(); await p.tap('=Add to Trip', { settle: 24 }); }],
  ] },
  { title: 'Getting ready', session: 'ready', points: ['<b>Bookings</b> and confirmation numbers', 'A <b>checklist</b> of what’s left to book', '<b>Packing lists</b> for everyone'], beats: [
    ['Logistics is where you get ready. Bookings has your flights, hotels and cars. Tap one for its confirmation number.', async p => { await p.tap('#logisticsTabBtn', { settle: 16 }); await p.point(); await p.tap(section('bookings')); await p.hold(); await p.scroll('=Memmo Príncipe Real', 200); await p.js(() => openStaySheet('d00')); await p.hold(2); await p.tap('.sheet-cancel'); }],
    ['The checklist shows what you still need to book.', async p => { await p.js(() => { toggleLogiSection('bookings'); document.querySelector('.screen.active .scroll-content').scrollTop = 0; }); await p.point(); await p.tap(section('checklist')); }],
    ['And everyone gets their own packing list.', async p => { await p.js(() => toggleLogiSection('checklist')); await p.point(); await p.tap(section('packing')); await p.js(() => document.querySelector('.packing-person-toggle').click()); await p.scroll('.packing-person-block', 60); }],
  ] },
  { title: 'Let the app help', session: 'help', points: ['<b>Immigration</b>: entry rules and forms', '<b>Recommendations</b> for your dates', '<b>AI assistant</b>: just ask'], beats: [
    ['Immigration lists the entry rules and forms for each country, and checks your passport dates. Always confirm on the official site.', async p => { await p.js(() => { goHome(); openTrip('japan', 'itinerary'); }, 24); await p.js(() => switchTripTab('logistics', document.getElementById('logisticsTabBtn')), 24); await p.js(() => { document.querySelector('.screen.active .scroll-content').scrollTop = 0; }); await p.point(); await p.tap(section('immigration')); await p.js(() => imCard('japan', 'jp')); await p.hold(); await p.scroll('#imBody', 70); }],
    ['Recommendations finds things to do and places to eat. If you like one, tap Add to Day.', async p => { await p.js(() => toggleLogiSection('immigration')); await p.js(() => { document.querySelector('.screen.active .scroll-content').scrollTop = 0; }); await p.point(); await p.tap(section('recommendations')); await p.scroll(section('recommendations'), 10); await p.hold(); await p.tap('=Add to day'); await p.hold(); await p.tap('.rec-days button', { settle: 20 }); }],
    ['Or just ask. Tell the AI assistant what to change, in plain English. Nothing is saved until you approve it.', async p => { await p.js(() => { goHome(); showScreen('screen-admin'); toggleAdminSection('aiSection'); aiTripSelect.value = 'portugal'; aiTripSelect.dispatchEvent(new Event('change')); }, 14); await p.scroll('#aiSectionHeader', 10); await p.point(); await p.type('#aiInput', 'Add dinner at Cantinho do Avillez at 8pm on Sep 30'); await p.tap('=Ask Assistant', { press: false }); }],
  ] },
  { title: 'Make it yours', session: 'yours', points: ['Choose your <b>notifications</b>', 'Light or <b>dark</b> mode', 'The <b>iPhone app</b> has widgets, and opens with no signal'], beats: [
    ['In Settings, choose your notifications, like activity reminders, when to leave, and flight changes.', async p => { await p.js(() => { goHome(); showScreen('screen-admin'); }, 12); await p.point(); await p.tap('#notifySectionHeader'); await p.scroll('#notifySectionHeader', 10); }],
    ['You can switch to dark mode, too.', async p => { await p.js(() => { toggleAdminSection('notifySection'); document.querySelector('.screen.active .scroll-content').scrollTop = 9999; }); await p.point(); await p.tap('[data-theme-value="dark"]', { settle: 14 }); }],
    ['Notifications come through our iPhone app. It also has home screen widgets, and opens your trips even with no signal. Ask me for an invite.', async p => { await p.js(() => { goHome(); openTrip('portugal', 'itinerary'); }, 24); await p.js(() => { document.querySelector('.screen.active .scroll-content').scrollTop = 0; }); await p.point(); }],
  ] },
  { ...card('Happy travels', 'The written guide has all the details'), session: 'intro', beats: [
    ['That’s the tour. The written guide has all the details, and if something looks wrong, just ask me. Happy travels!'],
  ] },
];

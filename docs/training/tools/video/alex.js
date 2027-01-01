// Who the video and the training page are shown as: Alex, a user who plans trips.
const ME = { email: 'alex@example.com', displayName: 'Alex', uid: 'u3' };

function seed() {
  delete require.cache[require.resolve('../seed')];
  const s = require('../seed')('erik@example.com');
  const J = s.trips.japan, L = J.logistics;
  // The narrator's view is a planner's: Alex owns both trips, and travels with Sam
  J.ownerId = s.trips.portugal.ownerId = ME.email;
  s.passports.users = { 'alex@example,com': { p1: { name: 'Alex', country: 'US', expiry: '2031-06-14', createdAt: 1 }, p2: { name: 'Sam', country: 'US', expiry: '2029-02-20', createdAt: 2 } } };
  L.immigration.travelers = [{ name: 'Alex', country: 'US' }, { name: 'Sam', country: 'US' }];
  L.immigration.countries[0].items[0].travelers = ['Alex', 'Sam'];
  L.immigrationChecks = { jp_vjw_alex: true };
  s.trips.portugal.logistics.packingList[0].person = 'Alex'; s.trips.portugal.logistics.packingList[1].person = 'Sam';
  s.access['alex@example,com'].trips = { portugal: true, japan: true };
  return s;
}

module.exports = { ME, seed };

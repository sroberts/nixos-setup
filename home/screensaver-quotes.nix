{ lib, pkgs }:
# Spy- and hacker-movie quotes, one per tte pass, each with who said it.
# Wording and speakers come from the films' Wikiquote pages, except The
# Gray Man, which has none: its two lines are from fan quote sites
# (moviemistakes.com, moviequotesandmore.com, thyquotes.com), whose wording
# disagrees slightly. Lives of Others lines are Wikiquote's English
# translation. Each entry becomes its own text file at build time: the
# quote wrapped to 52 columns at word boundaries, a blank line, then
# "— Speaker" and the film right-aligned under the block (tte centres the
# block as a whole, not line by line).
#
# A one-speaker quote sets `who`. A dialogue exchange leaves `who` null and
# names each speaker inline, "Name: line", one line per "\n"; its
# attribution is just "— Film".
let
  quotes = [
    {
      who = "James Bond";
      film = "Dr. No (1962)";
      text = "Bond. James Bond.";
    }
    {
      who = "James Bond";
      film = "Dr. No (1962)";
      text = "That's a Smith & Wesson, and you've had your six.";
    }
    {
      who = null;
      film = "Goldfinger (1964)";
      text = "Bond: Do you expect me to talk?\nGoldfinger: No, Mr. Bond, I expect you to die!";
    }
    {
      who = "Auric Goldfinger";
      film = "Goldfinger (1964)";
      text = "Mr Bond, they have a saying in Chicago: 'Once is happenstance. Twice is coincidence. The third time it's enemy action.'";
    }
    {
      who = "James Bond";
      film = "On Her Majesty's Secret Service (1969)";
      text = "We have all the time in the world.";
    }
    {
      who = null;
      film = "GoldenEye (1995)";
      text = "Trevelyan: For England, James?\nBond: No. For me.";
    }
    {
      who = "Elliot Carver";
      film = "Tomorrow Never Dies (1997)";
      text = "Words are the new weapons, satellites the new artillery.";
    }
    {
      who = null;
      film = "The World Is Not Enough (1999)";
      text = "Elektra: I could have given you the world.\nBond: The world is not enough.\nElektra: Foolish sentiment.";
    }
    {
      who = null;
      film = "Casino Royale (2006)";
      text = "Vesper: I'm the money.\nBond: Every penny of it.";
    }
    {
      who = "James Bond";
      film = "Casino Royale (2006)";
      text = "I'm sorry. That last hand... nearly killed me.";
    }
    {
      who = "M";
      film = "Skyfall (2012)";
      text = "Orphans always make the best recruits.";
    }
    {
      who = "M";
      film = "Skyfall (2012)";
      text = "Regret is unprofessional.";
    }
    {
      who = "Q";
      film = "Skyfall (2012)";
      text = "I'll hazard I can do more damage on my laptop sitting in my pyjamas before my first cup of Earl Grey than you can do in a year in the field.";
    }
    {
      who = "Voice on tape";
      film = "Mission: Impossible (1996)";
      text = "Your mission, Jim, should you choose to accept it...";
    }
    {
      who = "Voice on tape";
      film = "Mission: Impossible (1996)";
      text = "This tape will self-destruct in five seconds. Good luck, Jim.";
    }
    {
      who = "Ethan Hunt";
      film = "Mission: Impossible (1996)";
      text = "Kittridge, you've never seen me very upset.";
    }
    {
      who = "Alan Hunley";
      film = "Mission: Impossible - Rogue Nation (2015)";
      text = "Sir, Hunt is the living manifestation of destiny, and he has made you... his mission.";
    }
    {
      who = "The Professor";
      film = "The Bourne Identity (2002)";
      text = "Look at this. Look at what they make you give.";
    }
    {
      who = "Jason Bourne";
      film = "The Bourne Identity (2002)";
      text = "Who has a safety deposit box full of... money and six passports and a gun?";
    }
    {
      who = "Jason Bourne";
      film = "The Bourne Identity (2002)";
      text = "How can I know that and not know who I am?";
    }
    {
      who = "Alexander Conklin";
      film = "The Bourne Identity (2002)";
      text = "I don't send you to kill! I send you to be invisible.";
    }
    {
      who = "Jason Bourne";
      film = "The Bourne Ultimatum (2007)";
      text = "Get some rest, Pam. You look tired.";
    }
    {
      who = "Jason Bourne";
      film = "The Bourne Ultimatum (2007)";
      text = "I remember. I remember everything.";
    }
    {
      who = "Sam";
      film = "Ronin (1998)";
      text = "Whenever there is any doubt, there is no doubt. That's the first thing they teach you.";
    }
    {
      who = "Sam";
      film = "Ronin (1998)";
      text = "Lady, I never walk into a place I don't know how to walk out of.";
    }
    {
      who = "Vincent";
      film = "Ronin (1998)";
      text = "Everyone's your brother until the rent comes due.";
    }
    {
      who = "Harry Hart";
      film = "Kingsman: The Secret Service (2014)";
      text = "Manners maketh man.";
    }
    {
      who = "Harry Hart";
      film = "Kingsman: The Secret Service (2014)";
      text = "A suit is the modern gentleman's armour. And the Kingsman agents are the new knights.";
    }
    {
      who = null;
      film = "Bridge of Spies (2015)";
      text = "Donovan: Aren't you worried?\nAbel: Would it help?";
    }
    {
      who = "Turner";
      film = "Three Days of the Condor (1975)";
      text = "Listen. I work for the CIA. I'm not a spy. I just read books.";
    }
    {
      who = null;
      film = "Three Days of the Condor (1975)";
      text = "Atwood: Otherwise...\nJoubert: Otherwise does not exist.";
    }
    {
      who = "Nathan Muir";
      film = "Spy Game (2001)";
      text = "When did Noah build the ark, Gladys? Before the rain.";
    }
    {
      who = "Nathan Muir";
      film = "Spy Game (2001)";
      text = "She had worked both ends against the middle for so long, the middle decided to give up and go home.";
    }
    {
      who = "Harry Lime";
      film = "The Third Man (1949)";
      text = "Oh, Holly, you and I aren't heroes. The world doesn't make any heroes outside of your stories.";
    }
    {
      who = "Major Calloway";
      film = "The Third Man (1949)";
      text = "Death's at the bottom of everything, Martins. Leave death to the professionals.";
    }
    {
      who = "Alicia Huberman";
      film = "Notorious (1946)";
      text = "I'm allergic to American agents. Their fine points don't particularly appeal to me.";
    }
    {
      who = "Thomas Reynolds";
      film = "Enemy of the State (1998)";
      text = "The only privacy that's left is the inside of your head.";
    }
    {
      who = "Carl";
      film = "Munich (2005)";
      text = "The only thing that really scares you guys is stillness.";
    }
    {
      who = "Admiral Greer";
      film = "The Hunt for Red October (1990)";
      text = "Now, understand, Commander: The torpedo did not self-destruct. You heard it hit the hull. And I... was never here.";
    }
    {
      who = "Captain Marko Ramius";
      film = "The Hunt for Red October (1990)";
      text = "A great day, comrades. We sail into history.";
    }
    {
      who = null;
      film = "Patriot Games (1992)";
      text = "Greer: Tell me one thing in life that is absolutely for certain.\nRyan: My daughter's love.";
    }
    {
      who = "The coroner";
      film = "Atomic Blonde (2017)";
      text = "Miss Lloyd, in Germany, we don't make simple mistakes.";
    }
    {
      who = "Maya";
      film = "Zero Dark Thirty (2012)";
      text = "You can't run a global network of interconnected cells from a cave.";
    }
    {
      who = "Edward Wilson";
      film = "The Good Shepherd (2006)";
      text = "It isn't about dedication and loyalty, it's about belief in what we do.";
    }
    {
      who = "Susan Cooper";
      film = "Spy (2015)";
      text = "Well-behaved women often make history.";
    }
    {
      who = "Dr. Evil";
      film = "Austin Powers: International Man of Mystery (1997)";
      text = "There's nothing more pathetic than an aging hipster.";
    }
    {
      who = null;
      film = "Thunderball (1965)";
      text = "Bond: Everything you give me...\nQ: ...is treated with equal contempt. Yes, I know.";
    }
    {
      who = "James Bond";
      film = "You Only Live Twice (1967)";
      text = "Oh the things I do for England.";
    }
    {
      who = "Blofeld";
      film = "You Only Live Twice (1967)";
      text = "You only live twice, Mr. Bond.";
    }
    {
      who = "Mr. Big";
      film = "Live and Let Die (1973)";
      text = "Names is for tombstones, baby!";
    }
    {
      who = "Sheriff J.W. Pepper";
      film = "Live and Let Die (1973)";
      text = "Secret AGENT? On WHOSE side?";
    }
    {
      who = "Lazar";
      film = "The Man with the Golden Gun (1974)";
      text = "Mr. Bond, bullets do not kill. It is the finger that pulls the trigger.";
    }
    {
      who = null;
      film = "The Man with the Golden Gun (1974)";
      text = "Bond: Six bullets to your one?\nScaramanga: I only need one.";
    }
    {
      who = null;
      film = "The Spy Who Loved Me (1977)";
      text = "Bond: Q, have I ever let you down?\nQ: Frequently.";
    }
    {
      who = "Hugo Drax";
      film = "Moonraker (1979)";
      text = "You appear with the tedious inevitability of an unloved season.";
    }
    {
      who = "James Bond";
      film = "For Your Eyes Only (1981)";
      text = "That's détente, comrade. You don't have it, I don't have it!";
    }
    {
      who = null;
      film = "A View to a Kill (1985)";
      text = "May Day: Wow! What a view...\nZorin: ...to a kill!";
    }
    {
      who = "Mr. White";
      film = "Spectre (2015)";
      text = "I always knew death would wear a familiar face, but not yours.";
    }
    {
      who = null;
      film = "Spectre (2015)";
      text = "Madeleine: Why, given every other possible option, does a man choose the life of a paid assassin?\nBond: Well, it was that or the priesthood.";
    }
    {
      who = null;
      film = "Mission: Impossible - Ghost Protocol (2011)";
      text = "Benji: Now remember: 'Blue is glue!'\nEthan: And when it's red?\nBenji: Dead.";
    }
    {
      who = "Ethan Hunt";
      film = "Mission: Impossible - Ghost Protocol (2011)";
      text = "Failure to a terrorist is just a rehearsal for success.";
    }
    {
      who = "Erika Sloane";
      film = "Mission: Impossible - Fallout (2018)";
      text = "You use a scalpel. I prefer a hammer.";
    }
    {
      who = "Erika Sloane";
      film = "Mission: Impossible - Fallout (2018)";
      text = "The IMF is Halloween, Alan. A bunch of grown men in rubber masks playing trick-or-treat.";
    }
    {
      who = "Jason Bourne";
      film = "The Bourne Ultimatum (2007)";
      text = "This is where it started for me. This is where it ends.";
    }
    {
      who = "Marie";
      film = "The Bourne Supremacy (2004)";
      text = "But that's why we write it down. Because sooner or later, you remember something good.";
    }
    {
      who = "President Muffley";
      film = "Dr. Strangelove (1964)";
      text = "Gentlemen, you can't fight in here! This is the War Room!";
    }
    {
      who = "The Jackal";
      film = "The Day of the Jackal (1973)";
      text = "This is a once in a lifetime job. Whoever does it can never work again.";
    }
    {
      who = null;
      film = "The Day of the Jackal (1973)";
      text = "Rodin: What codename will you use?\nThe Jackal: Why not 'the Jackal'?";
    }
    {
      who = "Ben Marco";
      film = "The Manchurian Candidate (1962)";
      text = "Intelligence officer. Stupidity officer is more like it.";
    }
    {
      who = "Dr. Yen Lo";
      film = "The Manchurian Candidate (1962)";
      text = "His brain has not only been washed, as they say, it's been dry-cleaned.";
    }
    {
      who = "Maxwell Smart";
      film = "Get Smart (2008)";
      text = "Freeze, times infinity.";
    }
    {
      who = null;
      film = "Get Smart (2008)";
      text = "Smart: Well, not everything's a competition.\nAgent 99: If it were, I'd win.";
    }
    {
      who = null;
      film = "Atomic Blonde (2017)";
      text = "Percival: Truth and lies. People like us don't know the difference.\nLorraine: No, we know the difference, David. We choose to ignore it.";
    }
    {
      who = "Lorraine Broughton";
      film = "Atomic Blonde (2017)";
      text = "You know those movies where the picture just starts to slow down... and melt? Then catch fire? Well, that's Berlin.";
    }
    {
      who = "David Percival";
      film = "Atomic Blonde (2017)";
      text = "Ironic. The news will tell them there will be no more secrets. But you and I, we both know that's not true. This world is run on secrets.";
    }
    {
      who = null;
      film = "Atomic Blonde (2017)";
      text = "Percival: It's a double pleasure to deceive the deceiver.\nLorraine: Niccolo Machiavelli. It was on your shelf.";
    }
    {
      who = null;
      film = "Atomic Blonde (2017)";
      text = "Delphine: When you tell the truth, you look different. Your eyes change.\nLorraine: Thanks for the warning.";
    }
    {
      who = "Austin Powers";
      film = "Austin Powers: International Man of Mystery (1997)";
      text = "It's freedom, baby, yeah!";
    }
    {
      who = "Golda Meir";
      film = "Munich (2005)";
      text = "Every civilization finds it necessary to negotiate compromises with its own values.";
    }
    {
      who = null;
      film = "Munich (2005)";
      text = "Carl: It's strange, isn't it, to think of oneself as an assassin?\nAvner: Think of yourself as something else then.";
    }
    {
      who = "Aisha";
      film = "Body of Lies (2008)";
      text = "A man is not his job.";
    }
    {
      who = "Osbourne Cox";
      film = "Burn After Reading (2008)";
      text = "Next to you, we all have a drinking problem!";
    }
    {
      who = "Dreyman";
      film = "The Lives of Others (2006)";
      text = "Can someone who has heard this music, I mean truly heard it, really be a bad person?";
    }
    {
      who = "Clover Wilson";
      film = "The Good Shepherd (2006)";
      text = "Agency first, God second.";
    }
    {
      who = "James Bond";
      film = "The Living Daylights (1987)";
      text = "I only kill professionals.";
    }
    {
      who = null;
      film = "The Living Daylights (1987)";
      text = "Pushkin: Butchers.\nWhitaker: Surgeons. They cut away society's dead flesh.";
    }
    {
      who = "General Georgi Koskov";
      film = "The Living Daylights (1987)";
      text = "For you I have great affection, but we have an old saying: duty has no sweethearts.";
    }
    {
      who = "Colonel Moon";
      film = "Die Another Day (2002)";
      text = "I studied at Oxford and Harvard. Majored in Western hypocrisy.";
    }
    {
      who = "James Bond";
      film = "Quantum of Solace (2008)";
      text = "I don't think the dead care about vengeance.";
    }
    {
      who = "James Bond";
      film = "Quantum of Solace (2008)";
      text = "If they wanted his soul, they should have made a deal with a priest.";
    }
    {
      who = null;
      film = "Quantum of Solace (2008)";
      text = "Camille: Friend of yours?\nBond: I don't have any friends.";
    }
    {
      who = "Swanbeck";
      film = "Mission: Impossible II (2000)";
      text = "This is not mission difficult, Mr. Hunt, it's mission impossible.";
    }
    {
      who = "Ethan Hunt";
      film = "Mission: Impossible II (2000)";
      text = "If I let you know where I'm going, I won't be on holiday.";
    }
    {
      who = "Owen Davian";
      film = "Mission: Impossible III (2006)";
      text = "Oh no, it's fine. I always spill red wine on my white custom-made shirt.";
    }
    {
      who = "Benji Dunn";
      film = "Mission: Impossible III (2006)";
      text = "Okay, you're on Interpol's most wanted list. And that, by the way, is a spectacular list to be on.";
    }
    {
      who = "Aaron Cross";
      film = "The Bourne Legacy (2012)";
      text = "I'm still trying to figure out if you're supposed to kill me or give me a pep-talk.";
    }
    {
      who = "Eric Byer";
      film = "The Bourne Legacy (2012)";
      text = "We are morally indefensible, and absolutely necessary.";
    }
    {
      who = "Mark Turso";
      film = "The Bourne Legacy (2012)";
      text = "You were given a Ferrari and your people treated it like a lawnmower.";
    }
    {
      who = "Robert Dewey";
      film = "Jason Bourne (2016)";
      text = "Better get some sleep, kid. You got a long 24 hours ahead of you.";
    }
    {
      who = "Poppy Adams";
      film = "Kingsman: The Golden Circle (2017)";
      text = "I don't like easy. I like proof.";
    }
    {
      who = "Agent Tequila";
      film = "Kingsman: The Golden Circle (2017)";
      text = "That's 1963 Statesman Reserve. You just made it personal.";
    }
    {
      who = "Harry Hart";
      film = "Kingsman: The Golden Circle (2017)";
      text = "This is not the end. It is not the beginning of the end. But it is, perhaps, the end of the beginning.";
    }
    {
      who = "Smith";
      film = "The 39 Steps (1935)";
      text = "These men will stick at nothing.";
    }
    {
      who = "Rick Blaine";
      film = "Casablanca (1942)";
      text = "Of all the gin joints in all the towns in all the world, she walks into mine.";
    }
    {
      who = "Captain Renault";
      film = "Casablanca (1942)";
      text = "Major Strasser has been shot. Round up the usual suspects.";
    }
    {
      who = "Rick Blaine";
      film = "Casablanca (1942)";
      text = "Louis, I think this is the beginning of a beautiful friendship.";
    }
    {
      who = null;
      film = "Clear and Present Danger (1994)";
      text = "Ryan: No, no, no! Not black and white Ritter, right and wrong!\nRitter: Gray! The world is gray, Jack!";
    }
    {
      who = "Jack Ryan";
      film = "Clear and Present Danger (1994)";
      text = "I'm sorry, Mr. President, I don't dance.";
    }
    {
      who = "Lester Siegel";
      film = "Argo (2012)";
      text = "We did suicide missions in the army that had better odds than this.";
    }
    {
      who = "Jack O'Donnell";
      film = "Argo (2012)";
      text = "If we wanted applause, we would have joined the circus.";
    }
    {
      who = "Tony Mendez";
      film = "Argo (2012)";
      text = "Or you could just send in training wheels and meet them at the border with Gatorade.";
    }
    {
      who = "Alejandro Gillick";
      film = "Sicario (2015)";
      text = "Nothing will make sense to your American ears, and you will doubt everything that we do, but in the end you will understand.";
    }
    {
      who = null;
      film = "Sicario (2015)";
      text = "Kate: What's our objective?\nGraver: To dramatically overreact.";
    }
    {
      who = "Alejandro Gillick";
      film = "Sicario (2015)";
      text = "You are not a wolf. And this is the land of wolves now.";
    }
    {
      who = "Albert Gibson";
      film = "True Lies (1994)";
      text = "You know what? I'm sick of being in the van. You guys can be in the van next time.";
    }
    {
      who = "Elliot Carver";
      film = "Tomorrow Never Dies (1997)";
      text = "The distance between insanity and genius is measured only by success.";
    }
    {
      who = "Renard";
      film = "The World Is Not Enough (1999)";
      text = "A man tires of being executed.";
    }
    {
      who = "M";
      film = "Dr. No (1962)";
      text = "If you carry a double-O number, it means you're licensed to kill, not get killed.";
    }
    {
      who = "Szell";
      film = "Marathon Man (1976)";
      text = "Is it safe?";
    }
    {
      who = "Dr. Christian Szell";
      film = "Marathon Man (1976)";
      text = "You're weak. Your father was weak in his way. Your brother in his, now you in yours. You are all so predictable.";
    }
    {
      who = "Harry Caul";
      film = "The Conversation (1974)";
      text = "I'm not afraid of death but I am afraid of murder.";
    }
    {
      who = "Harry Caul";
      film = "The Conversation (1974)";
      text = "I build all my own equipment.";
    }
    {
      who = "Professor Michael Armstrong";
      film = "Torn Curtain (1966)";
      text = "It takes a scientist to pick a scientist's brain.";
    }
    {
      who = "Victoria";
      film = "Red (2010)";
      text = "I kill people, dear.";
    }
    {
      who = "Ivan Simonov";
      film = "Red (2010)";
      text = "I miss the old days. I haven't killed anyone in years.";
    }
    {
      who = "James B. Donovan";
      film = "Bridge of Spies (2015)";
      text = "Everyone will hate me, but at least I'll lose.";
    }
    {
      who = "George Smiley";
      film = "Tinker Tailor Soldier Spy (2011)";
      text = "He's a fanatic. And the fanatic is always concealing a secret doubt.";
    }
    {
      who = "Control";
      film = "Tinker Tailor Soldier Spy (2011)";
      text = "Nothing is genuine anymore!";
    }
    {
      who = "Bill Haydon";
      film = "Tinker Tailor Soldier Spy (2011)";
      text = "I had to pick a side, George. And the West has become so very ugly...";
    }
    {
      who = "Johnny English";
      film = "Johnny English (2003)";
      text = "A good agent doesn't need gadgets. The only gadgets I've ever needed are a sharp eye, a finely tuned ear and a slightly bigger brain than is strictly necessary.";
    }
    {
      who = "Johnny English";
      film = "Johnny English (2003)";
      text = "The word 'mistake' sir is not one that appears in my dictionary.";
    }
    {
      who = "Neil";
      film = "Tenet (2020)";
      text = "What's happened's happened. Which is an expression of faith in the mechanics of the world. It's not an excuse to do nothing.";
    }
    {
      who = "Brill";
      film = "Enemy of the State (1998)";
      text = "In guerrilla warfare they taught us to use our weaknesses as strengths.";
    }
    {
      who = "Robert Clayton Dean";
      film = "Enemy of the State (1998)";
      text = "Oh, conspiracy theorists of the world, unite.";
    }
    {
      who = "Maya";
      film = "Zero Dark Thirty (2012)";
      text = "I believe I was spared so I could finish the job.";
    }
    {
      who = null;
      film = "The Good Shepherd (2006)";
      text = "Palmi: You're the guys that scare me. You're the people that make big wars.\nWilson: No, we make sure the wars are small ones.";
    }
    {
      who = "Rick Ford";
      film = "Spy (2015)";
      text = "Well, I make a habit out of doing things that people say I can't do.";
    }
    {
      who = null;
      film = "Three Days of the Condor (1975)";
      text = "Atwood: Where did he learn evasive moves?\nHiggins: He reads.";
    }
    {
      who = "Nathan Muir";
      film = "Spy Game (2001)";
      text = "Put away some money so you can die someplace warm and don't ever touch it.";
    }
    {
      who = "Nathan Muir";
      film = "Spy Game (2001)";
      text = "Technology gets better everyday. That's fine. But most of the time all you need is a stick of gum, a pocket knife and a smile.";
    }
    {
      who = "Nathan Muir";
      film = "Spy Game (2001)";
      text = "You go off the reservation, I will not come after you.";
    }
    {
      who = "Nathan Muir";
      film = "Spy Game (2001)";
      text = "Don't ever risk your life or career for an asset. If it comes down to you or them... send flowers.";
    }
    {
      who = "Nathan Muir";
      film = "Spy Game (2001)";
      text = "What if she were an asset? You told her four lies that now have to be true.";
    }
    {
      who = null;
      film = "Spy Game (2001)";
      text = "Bishop: I thought spies drank martinis.\nMuir: Scotch, never less than twelve years old.\nBishop: Is that right? Agency rules?\nMuir: My rules.";
    }
    {
      who = null;
      film = "Spy Game (2001)";
      text = "Bishop: Happy Birthday, Nathan. Did you know Langley has seven different birth dates for you?\nMuir: And they're all wrong.";
    }
    {
      who = null;
      film = "Spy Game (2001)";
      text = "Muir: The man reading the menu. Threat?\nBishop: Only to the hostess.";
    }
    {
      who = "Troy Fogler";
      film = "Spy Game (2001)";
      text = "No one knows Nathan, not really.";
    }
    {
      who = "Solomon Lane";
      film = "Mission: Impossible - Fallout (2018)";
      text = "I don't care in the least what people think or feel.";
    }
    {
      who = "Lloyd Hansen";
      film = "The Gray Man (2022)";
      text = "If you wanna make an omelet, you gotta kill some people.";
    }
    {
      who = "Lloyd Hansen";
      film = "The Gray Man (2022)";
      text = "Extra ten million to the first guy to put a bullet in this Ken doll's brain.";
    }
    {
      who = "Razor";
      film = "Hackers (1995)";
      text = "Remember, hacking is more than just a crime. It's a survival trait.";
    }
    {
      who = "The Plague";
      film = "Hackers (1995)";
      text = "There is no right or wrong, just fun and boring.";
    }
    {
      who = "Acid Burn";
      film = "Hackers (1995)";
      text = "Never send a boy to do a woman's job.";
    }
    {
      who = "Joshua";
      film = "WarGames (1983)";
      text = "A STRANGE GAME. THE ONLY WINNING MOVE IS NOT TO PLAY.";
    }
    {
      who = "Joshua";
      film = "WarGames (1983)";
      text = "SHALL WE PLAY A GAME?";
    }
    {
      who = "Stephen Falken";
      film = "WarGames (1983)";
      text = "General, you are listening to a machine! Do the world a favor and don't act like one.";
    }
    {
      who = null;
      film = "Sneakers (1992)";
      text = "Carl: So, it's a code-breaker.\nBishop: No, it's The code-breaker. No more secrets.";
    }
    {
      who = "Cosmo";
      film = "Sneakers (1992)";
      text = "The world isn't run by weapons anymore, or energy, or money, it's run by little ones and zeroes, little bits of data. It's all just electrons.";
    }
    {
      who = null;
      film = "Sneakers (1992)";
      text = "Bishop: Organized crime?\nCosmo: Ha, don't kid yourself. It's not that organized.";
    }
    {
      who = null;
      film = "The Net (1995)";
      text = "Devlin: Computers are your life, aren't they?\nAngela: Yes. The perfect hiding place.";
    }
    {
      who = "Spoon Boy";
      film = "The Matrix (1999)";
      text = "There is no spoon.";
    }
    {
      who = "Morpheus";
      film = "The Matrix (1999)";
      text = "Unfortunately, no one can be... told what the Matrix is. You have to see it for yourself.";
    }
    {
      who = "Morpheus";
      film = "The Matrix (1999)";
      text = "Remember: all I'm offering is the truth. Nothing more.";
    }
    {
      who = "Master Control Program";
      film = "Tron (1982)";
      text = "End of Line.";
    }
    {
      who = "Flynn";
      film = "Tron (1982)";
      text = "Greetings, Programs!";
    }
    {
      who = "Rinzler";
      film = "Tron: Legacy (2010)";
      text = "I fight—for the users!";
    }
    {
      who = "Richard Mackey";
      film = "Tron: Legacy (2010)";
      text = "This year we put a “12” on the box.";
    }
    {
      who = "Sean Parker";
      film = "The Social Network (2010)";
      text = "A million dollars isn't cool. You know what's cool? A billion dollars.";
    }
    {
      who = "Erica Albright";
      film = "The Social Network (2010)";
      text = "The internet isn't written in pencil, Mark. It's written in ink.";
    }
    {
      who = "Mark Zuckerberg";
      film = "The Social Network (2010)";
      text = "A guy who makes a nice chair doesn't owe money to everyone who has ever built a chair.";
    }
    {
      who = "Milo Hoffman";
      film = "Antitrust (2001)";
      text = "Human knowledge belongs to the world.";
    }
    {
      who = "Gary Winston";
      film = "Antitrust (2001)";
      text = "This business is binary, you're a one or a zero. Alive or dead.";
    }
    {
      who = "Lex Murphy";
      film = "Jurassic Park (1993)";
      text = "It's a UNIX system, I know this!";
    }
    {
      who = "Milton Waddams";
      film = "Office Space (1999)";
      text = "I believe you have my stapler...";
    }
    {
      who = "Bill Lumbergh";
      film = "Office Space (1999)";
      text = "I'm going to need those TPS reports... ASAP...";
    }
    {
      who = "Edward Snowden";
      film = "Snowden (2016)";
      text = "No matter who you are, every day of your life, you're sitting in a database just ready to be looked at.";
    }
    {
      who = "Corbin O'Brian";
      film = "Snowden (2016)";
      text = "Secrecy is security and security is victory.";
    }
  ];
in
pkgs.runCommand "screensaver-quotes" { } (
  ''
    mkdir -p "$out"
    # render TEXT WHO FILM N — WHO may be empty (a dialogue exchange).
    # The file is the quote's lines unwrapped, a lone "@@", then the
    # attribution lines; screensaver-run lays it out for the screen.
    render() {
      {
        printf '%b\n' "$1"
        echo "@@"
        if [ -n "$2" ]; then
          echo "— $2"
          echo "$3"
        else
          echo "— $3"
        fi
      } > "$out/$4.txt"
    }
  ''
  + lib.concatImapStrings (
    i: q:
    "render ${lib.escapeShellArg q.text} ${
      lib.escapeShellArg (if q.who == null then "" else q.who)
    } ${lib.escapeShellArg q.film} ${toString i}\n"
  ) quotes
)

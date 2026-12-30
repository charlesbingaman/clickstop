# Security

## Report a problem

Please report a weakness in Clickstop privately, with [this form](https://github.com/charlesbingaman/clickstop/security/advisories/new). Only you and the developer can read it.
An ordinary issue is public from the first minute, so please don't use one for this.

If the form doesn't open for you, write to the email address on Clickstop's page in the App Store. In the EU it is shown there with the developer's details.

What helps: the version (Clickstop > About Clickstop), what someone could do with the weakness, the steps to see it, and whether you know of anyone who has already used it.

## What happens then

1. The report is checked, and you get an answer.
2. If it is a weakness, it is fixed first and explained afterwards. The fix is a free update.
3. The release notes say what was fixed. You are named there if you want to be.
4. A weakness that is already being used against people, or a severe incident, is also reported to the authorities where the law asks for it, such as Article 14 of the EU's Cyber Resilience Act.

Please give the fix a fair amount of time before you publish the details. Nobody who looks for weaknesses in good faith, on their own devices and without touching other people's data, has to fear trouble for it.

## Which versions

The newest version gets the fixes. The App Store installs updates by itself, unless that is turned off.

## What Clickstop is made of

It has no server and no account. It uses the network only for a camera over Wi-Fi, for a phone or tablet as a remote, and for the client's page, and each of them only after it is turned on.

The app is built from the code in this repository and Apple's own frameworks. The one part made by others is [TweetNaCl.js](https://github.com/dchest/tweetnacl-js) 1.0.3, unchanged, in the pages for phones and tablets.
How those pages are encrypted is in [NOTICE.md](NOTICE.md).

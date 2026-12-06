// Jeanne script
VAR room_cleared = false

{room_cleared: -> cleared}

Jeanne! Where are we and where is Mark!?

You probably don't remember much due to your fall but the truth is I have no idea either. We were chased by this big monster and you suddenly tripped and fell in a hole somewhere. Mark suggested we seperate and he went to distract that monster.

I see... I'm going to find Mark.

Alright, Can I come with you? Together we are much safer and I can help you.


*[Accept Jeanne's help +20 Max HP]
Alright come with me. # Accept Jeanne's help
    -> END
    
    
*[Ignore Jeanne]
No you stay here.
    -> END

=== cleared ===
What the hell are those things?

Don't know, but I hope Mark is Safe. Theres an opening over there, let's check it out.

Stay Vigilant, we don't know when those things might come at us again.

Got it
-> END
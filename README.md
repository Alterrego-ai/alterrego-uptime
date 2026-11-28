# Surveillance Alterrego

Vérifie toutes les 5 minutes que le backend répond (`targets.txt`), depuis les serveurs de GitHub, donc même si le Mac mini est complètement arrêté.

- **Panne** (3 essais ratés en 40 s) : un ticket « 🔴 … injoignable » s'ouvre, et GitHub envoie un mail.
- **La panne dure** : un rappel est ajouté au ticket toutes les heures.
- **Retour à la normale** : un commentaire « rétabli » est ajouté et le ticket se ferme, avec un mail à chaque fois.

Test : Actions › Surveillance › *Run workflow*, case « Simuler une panne » cochée, puis relancer sans la cocher.
Ajouter une cible : une ligne dans `targets.txt`.

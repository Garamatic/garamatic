import { useState } from 'react'
import { SignIn, ArrowRight, Info, EnvelopeSimple } from '@phosphor-icons/react'
import { MUNICIPALITY } from '../config/municipality'

const API_BASE = import.meta.env.VITE_API_BASE ?? ''

export function LoginPage() {
  const [email, setEmail] = useState('')
  const [error, setError] = useState('')
  const [sent, setSent] = useState(false)
  const [sending, setSending] = useState(false)

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault()
    setError('')

    if (!email.trim()) {
      setError('Veuillez entrer votre adresse email.')
      return
    }

    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
      setError('Veuillez entrer une adresse email valide.')
      return
    }

    setSending(true)
    try {
      // The server mails a short-lived link. Nothing here proves identity: the
      // link does, which is the point — the browser cannot assert who it is.
      const response = await fetch(`${API_BASE}/api/portal/session/request`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ email: email.trim() }),
      })

      if (response.status === 429) {
        setError('Trop de tentatives. Réessayez dans quelques minutes.')
        return
      }
      if (!response.ok && response.status !== 202) {
        setError("Le service d'identification est momentanément indisponible.")
        return
      }

      setSent(true)
    } catch {
      setError('Impossible de contacter le service. Vérifiez votre connexion.')
    } finally {
      setSending(false)
    }
  }

  return (
    <div className="container-narrow py-16 md:py-24">
      <div className="bg-surface border-2 border-border p-8 md:p-12 shadow-md">
        <div className="text-center mb-8">
          <div className="w-14 h-14 rounded-full bg-white flex items-center justify-center mx-auto mb-4 border border-border shadow-md overflow-hidden">
            <img
              src="/desgoffe.svg"
              alt="Commune de Desgoffe"
              className="h-10 w-auto"
              loading="lazy"
            />
          </div>
          <h1 className="text-2xl md:text-3xl font-heading font-bold text-primary mb-2 uppercase tracking-wider">
            Connexion
          </h1>
          <p className="text-text-secondary italic">
            {sent
              ? 'Vérifiez votre boîte aux lettres.'
              : 'Nous vous envoyons un lien pour consulter vos demandes.'}
          </p>
        </div>

        {sent ? (
          <div className="text-center space-y-4" role="status" aria-live="polite">
            <EnvelopeSimple size={40} weight="duotone" className="mx-auto text-primary" />
            <p className="text-sm text-text-primary">
              Si <strong>{email}</strong> correspond à des demandes existantes, vous recevrez un
              lien de connexion dans quelques instants.
            </p>
            <p className="text-xs text-text-secondary">
              Le lien est valable 15 minutes.
              Pensez à vérifier vos courriers indésirables.
            </p>
            <button type="button" className="btn btn-secondary" onClick={() => setSent(false)}>
              Utiliser une autre adresse
            </button>
          </div>
        ) : (
        <form onSubmit={handleSubmit} className="space-y-6">
          <div>
            <label className="label" htmlFor="email">
              Adresse email
            </label>
            <input
              id="email"
              type="email"
              value={email}
              onChange={(e) => setEmail(e.target.value)}
              className={`input ${error ? 'input-error' : ''}`}
              placeholder="citoyen@desgoffe.be"
              autoComplete="email"
              autoFocus
              aria-invalid={!!error}
              aria-describedby={error ? 'email-error' : undefined}
            />
            {error && (
              <p id="email-error" className="error-text mt-2" aria-live="polite">{error}</p>
            )}
          </div>

          <button
            type="submit"
            className="btn btn-primary w-full py-3 text-base"
            disabled={sending}
          >
            <SignIn size={18} weight="bold" />
            {sending ? 'Envoi en cours…' : 'Recevoir mon lien de connexion'}
            <ArrowRight size={16} />
          </button>
        </form>
        )}

        <div className="mt-6 p-4 bg-accent-subtle rounded-md border border-border">
          <div className="flex items-start gap-2">
            <Info size={16} className="text-primary shrink-0 mt-0.5" />
            <div className="text-xs text-text-secondary space-y-1">
              <p className="font-medium text-text-primary">Identification</p>
              <p>
                Pour consulter vos demandes, saisissez l'adresse email utilisée lors de la
                soumission. Un lien de connexion vous sera envoyé par email : il prouve que vous
                avez accès à cette boîte, ce qu'une simple saisie ne prouve pas.
                L'identification via eID ou itsme sera progressivement déployée.
              </p>
            </div>
          </div>
        </div>

        <div className="mt-6 pt-6 border-t border-border text-center">
          <p className="text-xs text-text-muted">
            En cas de difficulté, contactez le Service Informatique au{' '}
            <a href={`tel:${MUNICIPALITY.phone}`} className="text-primary hover:underline">
              {MUNICIPALITY.phone}
            </a>.
          </p>
        </div>
      </div>
    </div>
  )
}
